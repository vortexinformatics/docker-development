<?php
// This trusted setup step only writes generated data. Project code runs after dropping privileges.
$parts = explode('/', $argv[1]);
$project = '/var/www/' . $parts[3];
$database = getenv('OFFLINE_MODE') === 'database';
$schema = getenv('OFFLINE_DATABASE') ?: 'offline';
$password = getenv('DB_MIGRATE_TEST_PASSWORD') ?: '';
function writeConfig(string $path, string $text): void {
	if (file_put_contents($path, $text) === false) throw new RuntimeException('Cannot write fixture configuration');
}
foreach (['web', 'hub2', 'hub', 'pay', 'api', 'gatemainapi'] as $service) {
	$dir = $project . '/' . $service . '/config';
	if (!is_dir($dir)) continue;
	$kind = preg_replace('/^gatemainapi$/', 'api', rtrim($service, '2'));
	$default = $dir . '/default-' . $kind . '.config.php';
	if (is_file($default)) {
		$add = $kind === 'web' ? "\nif (!defined('DIR_PAY')) define('DIR_PAY', dirname(DOC_ROOT) . '/pay/');\n" : '';
		writeConfig($dir . '/' . $kind . '.config.php', "<?php\nrequire __DIR__ . '/" . basename($default) . "';\n" . $add);
	}
	$prefix = $kind === 'web' ? '' : strtoupper($kind) . '\\';
	$constants = [
		'SERVER\ID' => 1, 'SERVER\DEBUG' => true, 'SERVER\IP' => '127.0.0.1',
		'DB\HOST' => '127.0.0.1', 'DB\PORT' => 3306, 'DB\TYPE' => 'mysql',
		'DB\USER' => 'offline', 'DB\PASSWORD' => $password, 'DB\ENCODING' => 'utf8mb4',
		'DB\NAME\\' . strtoupper($kind) => $schema, 'NOSQL\TYPE' => 'nomysql',
		'NOSQL\DATABASE' => $schema, 'MEMCACHED\HOST' => '127.0.0.1', 'MEMCACHED\PORT' => 11211
	];
	$text = "<?php\n";
	foreach ($constants as $name => $value) {
		$key = var_export($prefix . $name, true);
		$text .= "if (!defined($key)) define($key, " . var_export($value, true) . ");\n";
	}
	writeConfig($dir . '/connection.config.php', $text);
}
if ($database) {
	$connection = ['host' => 'php8-mysql', 'user' => 'offline', 'password' => $password, 'database' => $schema];
	if (is_dir($project . '/db-migrate')) {
		if (!is_dir($project . '/db-migrate/config')) mkdir($project . '/db-migrate/config');
		$config = ['targets' => [$schema => ['connection' => $connection]]];
		writeConfig($project . '/db-migrate/config/config.php', "<?php\nreturn " . var_export($config, true) . ";\n");
	}
	$deadline = time() + 55;
	do {
		try {
			$pdo = new PDO("mysql:host=127.0.0.1;dbname=$schema", 'offline', $password, [PDO::ATTR_TIMEOUT => 2]);
			if ($pdo->query('SELECT DATABASE()')->fetchColumn() === $schema) return;
		} catch (PDOException $error) {
			usleep(250000);
		}
	} while (time() < $deadline);
	throw new RuntimeException('Disposable MariaDB did not become ready');
}
