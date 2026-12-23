<?php
function ensure(bool $ok, string $what): void {
	if (!$ok) throw new RuntimeException($what);
}
$status = file_get_contents('/proc/self/status');
ensure((bool) preg_match('/^Uid:\s+65534\s+65534/m', $status), 'Expected unprivileged user');
ensure((bool) preg_match('/^CapEff:\s+0+$/m', $status), 'Unexpected capabilities');
ensure((bool) preg_match('/^NoNewPrivs:\s+1$/m', $status), 'Privilege escalation allowed');
ensure(array_values(array_diff(scandir('/sys/class/net'), ['.', '..'])) === ['lo'], 'Non-loopback interface');
ensure(!file_exists('/var/run/docker.sock'), 'Docker socket visible');
ensure(!is_writable(__FILE__) && !is_writable('/var/www') && !is_writable('/etc'), 'Writable code or root');
ensure(is_writable('/tmp'), 'Temp storage unavailable');
$database = getenv('OFFLINE_MODE') === 'database';
if ($database) {
	$db = new PDO('mysql:host=127.0.0.1;dbname=offline', 'offline', getenv('DB_MIGRATE_TEST_PASSWORD'));
	$db->exec('CREATE TABLE isolation_probe (id INT PRIMARY KEY)');
	$db->exec('INSERT INTO isolation_probe VALUES (1)');
	ensure((int) $db->query('SELECT COUNT(*) FROM isolation_probe')->fetchColumn() === 1, 'Fixture read failed');
	ensure(gethostbyname('php8-mysql') === '127.0.0.1', 'Fixture alias missing');
} else {
	ensure(!@fsockopen('127.0.0.1', 3306), 'Database reachable in standard mode');
}
echo 'PASS ', getenv('OFFLINE_MODE'), " - loopback only, no Docker socket, unprivileged, immutable code, disposable storage\n";
