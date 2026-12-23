using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;

internal static partial class OfflineTest {
	const string docker = @"C:\Program Files\Docker\Docker\resources\bin\docker.exe";
	static readonly string home = AppDomain.CurrentDomain.BaseDirectory;
	static readonly Regex segment = new Regex(@"\A[a-zA-Z0-9_][a-zA-Z0-9_-]*(?:\.[a-zA-Z0-9_-]+)*\z");
	static readonly Regex excluded = new Regex(@"\A(?:cache|logs?|tmp|temp|var|output|uploads?|contents|sessions?|dumps?|backups?|node_modules|certs?|secrets?|private|credentials?|keys|storage-local|certification|coverage|datafiles|fixtures-private|dist|build)\z", RegexOptions.IgnoreCase);
	static readonly Regex sensitive = new Regex(@"(?:^|[-_.])(?:credentials?|secrets?|tokens?|private|passwords?|passwd|auth|environment|env|prod(?:uction)?|live|local|backup|dump|keyfile|connection|connections|settings)(?:[-_.]|$)", RegexOptions.IgnoreCase);
	static readonly Regex allowed = new Regex(@"\.(?:php|inc|phtml|twig|xsd|graphql)\z", RegexOptions.IgnoreCase);
	static readonly Regex config_files = new Regex(@"\A(?:[a-z]+\.constants|constants|packages|menu|configuration|defaults|default-(?:hub|web|pay|api)\.config)\.php\z", RegexOptions.IgnoreCase);
	static long bytes;
	static int count;
	static bool found;
	static readonly List<KeyValuePair<FileInfo, string>> sources = new List<KeyValuePair<FileInfo, string>>();

	[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
	static extern uint GetFinalPathNameByHandle(SafeFileHandle file, StringBuilder path, uint size, uint flags);
	[DllImport("kernel32.dll", SetLastError = true)]
	static extern bool GetFileInformationByHandle(SafeFileHandle file, [Out] byte[] info);

	static void require(bool valid, string message) {
		if (!valid) throw new InvalidOperationException(message);
	}

	static string resource(string name) {
		using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
		using (var reader = new StreamReader(stream)) {
			return reader.ReadToEnd().Replace("\r\n", "\n");
		}
	}

	// Do not follow junctions, symbolic links or extra hard links, including during a rename.
	static byte[] readFile(FileInfo file) {
		using (var input = new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.Read)) {
			var final = new StringBuilder(1024);
			var info = new byte[52];
			uint length = GetFinalPathNameByHandle(input.SafeFileHandle, final, 1024, 0);
			require(length > 0 && length < 1024 && String.Equals(final.ToString(), @"\\?\" + file.FullName, StringComparison.OrdinalIgnoreCase), "Unsafe source path");
			require(GetFileInformationByHandle(input.SafeFileHandle, info) && BitConverter.ToUInt32(info, 40) == 1, "Unsafe source link");
			require(input.Length <= 16 * 1024 * 1024, "Source file exceeds 16 MiB");
			var data = new byte[input.Length];
			int offset = 0;
			while (offset < data.Length) {
				int size = input.Read(data, offset, data.Length - offset);
				require(size > 0, "Incomplete source snapshot");
				offset += size;
			}
			return data;
		}
	}

	static void collect(DirectoryInfo directory, string relative, string test) {
		require((directory.Attributes & FileAttributes.ReparsePoint) == 0, "Unsafe project directory");
		foreach (var item in directory.EnumerateFileSystemInfos()) {
			string name = item.Name;
			if (name.StartsWith(".") || (item.Attributes & (FileAttributes.ReparsePoint | FileAttributes.Hidden | FileAttributes.System)) != 0) continue;
			if (name.Contains(":") || name.EndsWith(".") || name.EndsWith(" ")) continue;
			string path = relative + "/" + name;
			if (item is DirectoryInfo) {
				bool source_directory = (name == "cache" && relative.EndsWith("/storage")) ||
					(relative.Contains("/vendor/") && Regex.IsMatch(name, @"\A(?:cache|log|output|session)\z", RegexOptions.IgnoreCase));
				if (excluded.IsMatch(name) && !source_directory) continue;
				if (relative == "vortexinformatics") {
					string component = test.Split('/')[1];
					if (component == "hub2" && name != "hub2" && name != "pay") continue;
					if (component == "web" && !new [] { "web", "hub2", "pay", "db-migrate", "hub" }.Contains(name)) continue;
				}
				collect((DirectoryInfo)item, path, test);
				continue;
			}
			bool is_test = path == test;
			bool vendor = path.Contains("/vendor/");
			bool configuration = directory.Name.Equals("config", StringComparison.OrdinalIgnoreCase);
			if (configuration && !config_files.IsMatch(name)) continue;
			if (name.EndsWith(".config.php", StringComparison.OrdinalIgnoreCase) && !config_files.IsMatch(name)) continue;
			if (sensitive.IsMatch(name) && !vendor) continue;
			if (Regex.IsMatch(name, @"\A(?:config(?:\.inc)?|credentials?|secrets?|database|db|settings|parameters|wp-config|auth)\.php\z", RegexOptions.IgnoreCase)
				&& !vendor && !relative.EndsWith("/storage")) continue;
			bool migration = directory.Name == "migrations" && Regex.IsMatch(name, @"\A(?:[0-9]{8,14}_[a-z0-9_-]+\.sql|migrations\.json)\z");
			if (!allowed.IsMatch(name) && !migration && !(name == "installed.json" && relative.EndsWith("/vendor/composer"))) continue;
			bytes += ((FileInfo)item).Length;
			count++;
			require(bytes <= 384L * 1024 * 1024 && count <= 55000, "Source snapshot exceeds 384 MiB or 55,000 files");
			sources.Add(new KeyValuePair<FileInfo, string>((FileInfo)item, path));
			if (is_test) found = true;
		}
	}

	static void addText(ZipArchive zip, string path, string content) {
		using (var writer = new StreamWriter(zip.CreateEntry(path).Open(), new UTF8Encoding(false))) {
			writer.Write(content);
		}
	}

	static MemoryStream snapshot(string script, bool check) {
		var stream = new MemoryStream();
		using (var zip = new ZipArchive(stream, ZipArchiveMode.Create, true)) {
			if (!check) {
				string project = script.Split('/')[0];
				var directory = new DirectoryInfo(Path.Combine(root, project));
				require((new DirectoryInfo(root).Attributes & FileAttributes.ReparsePoint) == 0, "Unsafe project root");
				require(directory.Exists && directory.Name == project, "Unknown project");
				collect(directory, project, script);
				require(found, "Test missing or excluded by source policy");
				Console.Error.WriteLine("Preparing {0} files ({1} MiB) for {2}", count, bytes / 1048576, script);
				var options = new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = 12 };
				long actual = 0;
				System.Threading.Tasks.Parallel.ForEach(sources, options, entry => {
					var contents = readFile(entry.Key);
					lock (zip) {
						actual += contents.Length;
						require(actual <= 384L * 1024 * 1024, "Source snapshot too large");
						using (var output = zip.CreateEntry(entry.Value, CompressionLevel.Fastest).Open()) {
							output.Write(contents, 0, contents.Length);
						}
					}
				});
			}
			addText(zip, ".offline/verify.php", resource("verify.php"));
			addText(zip, ".offline/prepare.php", resource("prepare.php"));
		}
		stream.Position = 0;
		return stream;
	}

	// Windows command-line quoting. Docker receives argv directly, with no host shell.
	static string quote(string arg) {
		return "\"" + Regex.Replace(arg, @"(\\*)(""|$)", m => m.Groups[1].Value + m.Groups[1].Value + (m.Groups[2].Length == 0 ? "" : "\\\"")) + "\"";
	}

	static int invoke(IEnumerable<string> args, MemoryStream input, bool capture, out string output, int seconds) {
		string[] prefix = { "--host", "npipe:////./pipe/dockerDesktopLinuxEngine", "--config", Path.Combine(home, "client") };
		var settings = new ProcessStartInfo(docker, String.Join(" ", prefix.Concat(args).Select(quote)));
		settings.WorkingDirectory = home;
		settings.UseShellExecute = false;
		settings.RedirectStandardInput = true;
		settings.RedirectStandardOutput = capture;
		settings.EnvironmentVariables.Clear();
		settings.EnvironmentVariables["SystemRoot"] = @"C:\Windows";
		settings.EnvironmentVariables["PATH"] = @"C:\Windows\System32;C:\Program Files\Docker\Docker\resources\bin";
		settings.EnvironmentVariables["USERPROFILE"] = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
		using (var process = Process.Start(settings)) {
			var read = capture ? process.StandardOutput.ReadToEndAsync() : null;
			var write = System.Threading.Tasks.Task.Run(() => {
				try {
					if (input != null) input.CopyTo(process.StandardInput.BaseStream);
				} catch (IOException) {
					// Early Docker failure closes stdin. Its exit code is reported below.
				} finally {
					process.StandardInput.Close();
				}
			});
			if (!process.WaitForExit(seconds * 1000)) {
				process.Kill();
				throw new TimeoutException("Docker timed out");
			}
			write.Wait();
			output = capture ? read.Result.Trim() : "";
			return process.ExitCode;
		}
	}

	static string runClient(params string[] args) {
		string output;
		require(invoke(args, null, true, out output, 60) == 0, "Docker " + args[0] + " failed");
		return output;
	}

	static string[] common(string name) {
		return new [] { "run", "--pull=never", "--rm", "--name", name, "--label", "local.offline-test=1",
			"--read-only", "--security-opt=no-new-privileges", "--cap-drop=ALL", "--pids-limit=128",
			"--cpus=2", "--memory=1536m", "--memory-swap=1536m", "--log-driver=none",
			"--tmpfs=/tmp:rw,noexec,nosuid,nodev,size=512m,mode=1777" };
	}

	static int run(bool database, bool check, string script, string[] arguments) {
		string name = "offline-" + Guid.NewGuid().ToString("N");
		string db_id = null;
		string password = Guid.NewGuid().ToString("N");
		string schema = arguments.Length > 0 && new [] { "dreamurlaub", "gatemain", "gtabeds" }.Contains(arguments[0]) ? arguments[0] : "offline";
		using (var archive = snapshot(script, check)) {
			try {
				if (database) {
					var db_args = common(name + "-db").Concat(new [] {
						"-d", "--network=none", "--add-host=php8-mysql:127.0.0.1", "--user=mysql",
						"--tmpfs=/var/lib/mysql:rw,noexec,nosuid,nodev,size=768m,mode=1777",
						"--tmpfs=/run/mysqld:rw,noexec,nosuid,nodev,size=8m,mode=1777",
						"-e", "MARIADB_ROOT_PASSWORD=" + Guid.NewGuid().ToString("N"),
						"-e", "MARIADB_DATABASE=" + schema, "-e", "MARIADB_USER=offline", "-e", "MARIADB_PASSWORD=" + password,
						"--entrypoint=/usr/bin/timeout", db_image, "-k", "5", "420", "docker-entrypoint.sh", "mariadbd",
						"--bind-address=127.0.0.1", "--skip-name-resolve", "--skip-log-bin"
					});
					string id = runClient(db_args.ToArray());
					require(Regex.IsMatch(id, @"\A[a-f0-9]{64}\z"), "Invalid fixture container ID");
					db_id = id;
				}
				var args = new List<string>(common(name + "-php"));
				args.AddRange(new [] { "-i", "--network=" + (database ? "container:" + db_id : "none"),
					"--cap-add=SETUID", "--cap-add=SETGID", "--tmpfs=/var/www:rw,noexec,nosuid,nodev,size=640m,mode=755",
					"-e", "OFFLINE_TEST=1", "-e", "OFFLINE_MODE=" + (database ? "database" : "standard"),
					"-e", "HOME=/tmp", "-e", "TMPDIR=/tmp" });
				if (database) {
					args.AddRange(new [] { "-e", "DB_MIGRATE_TEST_HOST=php8-mysql", "-e", "DB_MIGRATE_TEST_USER=offline",
						"-e", "DB_MIGRATE_TEST_PASSWORD=" + password, "-e", "OFFLINE_DATABASE=" + schema,
						"-e", "PAYMENTREPORT_TEST_SCHEMA=" + schema });
				}
				args.AddRange(new [] { "--entrypoint=/bin/sh", php_image, "-ec", resource("start.sh"), "offline-test", "/var/www/" + script });
				args.AddRange(arguments);
				string unused;
				return invoke(args, archive, false, out unused, 390);
			} finally {
				if (db_id != null) {
					string unused;
					if (invoke(new [] { "stop", "--time=5", db_id }, null, true, out unused, 20) != 0) {
						Console.Error.WriteLine("Check the fixture container. Its lifetime is limited to 420 seconds.");
					}
				}
			}
		}
	}

	public static int Main(string[] args) {
		try {
			bool database = args.Length > 0 && args[0] == "--database";
			if (database) args = args.Skip(1).ToArray();
			if (args.Length == 0 || args[0] == "--help") {
				Console.WriteLine("offline-test [--database] project/.../test/file.php [arguments]");
				Console.WriteLine("offline-test [--database] --verify");
				return args.Length == 0 ? 2 : 0;
			}
			bool check = args[0] == "--verify";
			string script = check ? ".offline/verify.php" : args[0];
			string[] parts = script.Split('/');
			if (!check) {
				require(script.Length < 240 && parts.Length >= 3 && parts.All(s => segment.IsMatch(s)) &&
					parts.Skip(1).Take(parts.Length - 2).Any(s => s == "test" || s == "tests") &&
					script.EndsWith(".php", StringComparison.Ordinal), "Expected a relative PHP path under project/test or project/tests");
			}
			var arguments = args.Skip(1).ToArray();
			require(arguments.Length <= 24 && arguments.All(s => Regex.IsMatch(s, @"\A[a-zA-Z0-9_@.,:=+/-]{1,160}\z")), "Invalid test arguments");
			require(!check || arguments.Length == 0, "Verification takes no test arguments");
			return run(database, check, script, arguments);
		} catch (Exception error) {
			Console.Error.WriteLine("offline-test: " + error.GetBaseException().Message);
			return 125;
		}
	}
}
