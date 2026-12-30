param([string]$bin='C:\Program Files\PostgreSQL\17\bin')
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
$env:NODE_PATH=Join-Path $source 'node_modules'
$root=New-Item -ItemType Directory -Path (Join-Path $env:TEMP ("agrhi-deletion-"+[guid]::NewGuid()))
$data=Join-Path $root.FullName 'data'
$env:DELETION_TEST_SECRET=[guid]::NewGuid().ToString()
$env:DELETION_TEST_PORT=Get-Random -Minimum 51000 -Maximum 59000
$pass=Join-Path $root.FullName 'init.pass'
Set-Content -LiteralPath $pass -Value $env:DELETION_TEST_SECRET -Encoding Ascii
try {
  & "$bin\initdb.exe" -D $data --locale=C -E UTF8 -A scram-sha-256 -U deletion_test --pwfile=$pass --no-sync | Out-Null
  if ($LASTEXITCODE -ne 0) {throw 'init failed'}
  & "$bin\pg_ctl.exe" -D $data -l (Join-Path $root.FullName 'test.log') -o "-h 127.0.0.1 -p $env:DELETION_TEST_PORT" -w start
  if ($LASTEXITCODE -ne 0) {throw 'start failed'}
  try {
    $server=Join-Path $root.FullName 'Server'
    foreach($dir in 'services','middleware','routes','test','utils','db/migrations','db/rollbacks') {
      New-Item -ItemType Directory -Path (Join-Path $server $dir) -Force | Out-Null
    }
    foreach($file in 'services/accountDeletionWorker.js','services/accountDeletionServices.js','services/loginServices.js',
      'services/accountRoles.js','services/credentialBinding.js','services/forgotPasswordService.js','middleware/jwtChecker.js','middleware/adminChecker.js',
      'services/developerServices.js','services/userSafetyServices.js','services/moderationServices.js','services/retailManagementServices.js','services/termsServices.js','routes/visitorAnalyticsRoutes.js',
      'routes/accountDeletionRoutes.js','test/accountDeletion.test.js','test/accountDeletion.fixture.sql') {
      Copy-Item -LiteralPath (Join-Path $source $file) -Destination (Join-Path $server $file)
    }
    foreach($file in 'db/database.js','utils/emailSender.js','utils/logger.js') {
      New-Item -ItemType File -Path (Join-Path $server $file) | Out-Null
    }
    foreach($dir in 'db/migrations','db/rollbacks') {
      Copy-Item -Path (Join-Path $source "$dir/*.sql") -Destination (Join-Path $server $dir)
    }
    node --test (Join-Path $server 'test/accountDeletion.test.js')
    if ($LASTEXITCODE -ne 0) {throw 'test failed'}
  } finally { & "$bin\pg_ctl.exe" -D $data -w stop -m fast }
} finally {
  if ($root.FullName -eq (Join-Path $env:TEMP $root.Name) -and $root.Name -match '^agrhi-deletion-[a-f0-9-]{36}$' -and !(Test-Path (Join-Path $data 'postmaster.pid'))) { Remove-Item -LiteralPath $root.FullName -Recurse -Force }
}
