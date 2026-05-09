#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$securityProtocol = [Net.SecurityProtocolType]::Tls12
if ([Enum]::GetNames([Net.SecurityProtocolType]) -contains "Tls13") {
    $securityProtocol = $securityProtocol -bor [Net.SecurityProtocolType]::Tls13
}
[Net.ServicePointManager]::SecurityProtocol = $securityProtocol

$MySqlRootPassword = "123456"
$DefaultDatabase = "demo"
$NpmRegistry = "https://registry.npmmirror.com"
$MavenMirror = "https://maven.aliyun.com/repository/public"
$WingetSourceName = "winget"
$WingetMirror = "https://mirrors.ustc.edu.cn/winget-source"
$GitVersion = "2.54.0"
$GitWindowsTag = "v2.54.0.windows.1"
$GitDownloadUrl = "https://registry.npmmirror.com/-/binary/git-for-windows/$GitWindowsTag/Git-$GitVersion-64-bit.exe"
$MavenVersion = "3.9.15"
$MavenDownloadUrl = "https://mirrors.tuna.tsinghua.edu.cn/apache/maven/maven-3/3.9.15/binaries/apache-maven-3.9.15-bin.zip"
$MavenInstallRoot = Join-Path $env:ProgramFiles "Apache\Maven"

function Write-Title {
    param([string]$Text)

    Write-Host ""
    Write-Host "===================================" -ForegroundColor Cyan
    Write-Host " $Text" -ForegroundColor Cyan
    Write-Host "===================================" -ForegroundColor Cyan
}

function Write-Step {
    param([string]$Text)

    Write-Host ""
    Write-Host $Text -ForegroundColor Yellow
}

function Assert-Command {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Command not found: $Name"
    }
}

function Refresh-Path {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = @($machinePath, $userPath) -join ";"
}

function Configure-WingetMirror {
    Write-Step "Configuring winget China source mirror..."

    Assert-Command "winget"

    $sourceInfo = & winget source list --name $WingetSourceName --disable-interactivity 2>$null | Out-String
    if ($LASTEXITCODE -eq 0 -and $sourceInfo -match [regex]::Escape($WingetMirror)) {
        Write-Host "winget source already uses mirror: $WingetMirror"
        return
    }

    Write-Host "Switching winget source '$WingetSourceName' to: $WingetMirror"

    & winget source remove --name $WingetSourceName --disable-interactivity 2>$null | Out-Null

    $addArguments = @(
        "source", "add",
        "--name", $WingetSourceName,
        "--arg", $WingetMirror,
        "--trust-level", "trusted",
        "--accept-source-agreements",
        "--disable-interactivity"
    )

    & winget @addArguments
    if ($LASTEXITCODE -ne 0) {
        Write-Host "winget did not accept --trust-level. Retrying with legacy source add syntax." -ForegroundColor Yellow
        & winget source remove --name $WingetSourceName --disable-interactivity 2>$null | Out-Null
        & winget source add --name $WingetSourceName --arg $WingetMirror --accept-source-agreements --disable-interactivity
        if ($LASTEXITCODE -ne 0) {
            throw "winget mirror configuration failed. winget exit code: $LASTEXITCODE"
        }
    }

    & winget source update --name $WingetSourceName --disable-interactivity
    if ($LASTEXITCODE -ne 0) {
        throw "winget source update failed. winget exit code: $LASTEXITCODE"
    }
}

function Invoke-WingetInstall {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [string]$CommandName
    )

    Write-Step "Installing $Name..."

    Refresh-Path
    if ($CommandName -and (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
        Write-Host "$Name already exists. Skipping winget install."
        return
    }

    $arguments = @(
        "install",
        "--id", $Id,
        "--exact",
        "--source", "winget",
        "--silent",
        "--accept-package-agreements",
        "--accept-source-agreements"
    )

    & winget @arguments
    if ($LASTEXITCODE -ne 0) {
        Refresh-Path
        if ($CommandName -and (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
            Write-Host "$Name command is available after winget failure. Continuing."
            return
        }

        throw "$Name install failed. winget exit code: $LASTEXITCODE"
    }

    Refresh-Path
}

function Add-MachinePath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PathToAdd
    )

    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $parts = $machinePath -split ";" | Where-Object { $_ }
    if ($parts -notcontains $PathToAdd) {
        $newPath = @($parts + $PathToAdd) -join ";"
        [Environment]::SetEnvironmentVariable("Path", $newPath, "Machine")
    }

    Refresh-Path
}

function Download-File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    if (Test-Path $Destination) {
        Remove-Item -LiteralPath $Destination -Force
    }

    try {
        Invoke-WebRequest `
            -Uri $Url `
            -OutFile $Destination `
            -UseBasicParsing `
            -Headers @{ "User-Agent" = "Mozilla/5.0 setup.ps1" }

        if ((Test-Path $Destination) -and ((Get-Item $Destination).Length -gt 0)) {
            return
        }
    } catch {
        Write-Host "Invoke-WebRequest failed. Trying curl.exe..." -ForegroundColor Yellow
        Write-Host $_.Exception.Message -ForegroundColor Yellow
    }

    $curl = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if (-not $curl) {
        throw "Download failed and curl.exe was not found."
    }

    & $curl.Source `
        --location `
        --fail `
        --retry 3 `
        --connect-timeout 30 `
        --output $Destination `
        $Url

    if ($LASTEXITCODE -ne 0) {
        throw "curl.exe download failed. Exit code: $LASTEXITCODE"
    }

    if (-not (Test-Path $Destination) -or ((Get-Item $Destination).Length -eq 0)) {
        throw "Downloaded file is missing or empty: $Destination"
    }
}

function Install-Git {
    Write-Step "Installing Git..."

    Refresh-Path
    if (Get-Command "git" -ErrorAction SilentlyContinue) {
        Write-Host "Git already exists. Skipping install."
        return
    }

    $installer = Join-Path $env:TEMP "Git-$GitVersion-64-bit.exe"
    Write-Host "Downloading Git from: $GitDownloadUrl"
    Download-File -Url $GitDownloadUrl -Destination $installer

    Write-Host "Installing Git silently..."
    $process = Start-Process `
        -FilePath $installer `
        -ArgumentList @(
            "/VERYSILENT",
            "/NORESTART",
            "/NOCANCEL",
            "/SP-",
            "/CLOSEAPPLICATIONS",
            "/RESTARTAPPLICATIONS"
        ) `
        -Wait `
        -PassThru `
        -WindowStyle Hidden

    if ($process.ExitCode -ne 0) {
        throw "Git install failed. Installer exit code: $($process.ExitCode)"
    }

    $gitCmdPath = Join-Path $env:ProgramFiles "Git\cmd"
    if (Test-Path (Join-Path $gitCmdPath "git.exe")) {
        Add-MachinePath -PathToAdd $gitCmdPath
    }

    Refresh-Path
    if (-not (Get-Command "git" -ErrorAction SilentlyContinue)) {
        throw "Git installation finished, but git was not found in PATH."
    }
}

function Write-Utf8NoBomFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Content
    )

    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function New-WindowsService {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$DisplayName,

        [Parameter(Mandatory = $true)]
        [string]$BinaryPath
    )

    New-Service `
        -Name $Name `
        -DisplayName $DisplayName `
        -BinaryPathName $BinaryPath `
        -StartupType Automatic | Out-Null

    if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) {
        throw "Windows service creation failed: $Name"
    }
}

function Install-Maven {
    Write-Step "Installing Maven..."

    Refresh-Path
    if (Get-Command "mvn" -ErrorAction SilentlyContinue) {
        Write-Host "Maven already exists. Skipping install."
        return
    }

    $zipName = "apache-maven-$MavenVersion-bin.zip"
    $downloadUrl = $MavenDownloadUrl
    $tempZip = Join-Path $env:TEMP $zipName
    $extractRoot = Join-Path $env:TEMP "apache-maven-$MavenVersion"
    $targetPath = Join-Path $MavenInstallRoot "apache-maven-$MavenVersion"

    New-Item -ItemType Directory -Force -Path $MavenInstallRoot | Out-Null
    if (Test-Path $extractRoot) {
        Remove-Item -LiteralPath $extractRoot -Recurse -Force
    }

    Write-Host "Downloading Maven from: $downloadUrl"
    Download-File -Url $downloadUrl -Destination $tempZip

    Write-Host "Extracting Maven..."
    Expand-Archive -LiteralPath $tempZip -DestinationPath $extractRoot -Force

    $expandedPath = Join-Path $extractRoot "apache-maven-$MavenVersion"
    if (-not (Test-Path $expandedPath)) {
        throw "Maven archive structure was not recognized: $expandedPath"
    }

    if (Test-Path $targetPath) {
        Remove-Item -LiteralPath $targetPath -Recurse -Force
    }

    Move-Item -LiteralPath $expandedPath -Destination $targetPath
    [Environment]::SetEnvironmentVariable("MAVEN_HOME", $targetPath, "Machine")
    Add-MachinePath -PathToAdd (Join-Path $targetPath "bin")

    if (-not (Get-Command "mvn" -ErrorAction SilentlyContinue)) {
        throw "Maven installation finished, but mvn was not found in PATH."
    }
}

function Get-MySqlExecutable {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet("mysql", "mysqld")]
        [string]$Executable
    )

    $command = Get-Command $Executable -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }

    $searchRoots = @(
        "$env:ProgramFiles\MySQL",
        "${env:ProgramFiles(x86)}\MySQL"
    ) | Where-Object { $_ -and (Test-Path $_) }

    foreach ($root in $searchRoots) {
        $match = Get-ChildItem -LiteralPath $root -Recurse -Filter "$Executable.exe" -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match "\\bin\\$Executable\.exe$" } |
            Sort-Object FullName -Descending |
            Select-Object -First 1

        if ($match) {
            return $match.FullName
        }
    }

    return $null
}

function Get-MySqlService {
    return Get-Service -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like "MySQL*" -or $_.DisplayName -like "MySQL*" } |
        Sort-Object Name |
        Select-Object -First 1
}

function Install-MySql {
    Write-Step "Installing MySQL..."

    Refresh-Path
    $mysqld = Get-MySqlExecutable -Executable "mysqld"
    if ($mysqld) {
        Add-MachinePath -PathToAdd (Split-Path -Parent $mysqld)
    }

    if ($mysqld -or (Get-MySqlService)) {
        Write-Host "MySQL already exists. Skipping winget install."
        return
    }

    try {
        Invoke-WingetInstall -Id "Oracle.MySQL" -Name "MySQL" -CommandName "mysql"
        Refresh-Path
        $mysqld = Get-MySqlExecutable -Executable "mysqld"
        if ($mysqld) {
            Add-MachinePath -PathToAdd (Split-Path -Parent $mysqld)
            return
        }
    } catch {
        Refresh-Path
        $mysqld = Get-MySqlExecutable -Executable "mysqld"
        if ($mysqld) {
            Add-MachinePath -PathToAdd (Split-Path -Parent $mysqld)
        }

        if ($mysqld -or (Get-MySqlService)) {
            Write-Host "MySQL is installed after winget returned a non-zero code. Continuing."
            return
        }

        throw
    }
}

function Ensure-MySqlService {
    $service = Get-MySqlService
    if ($service) {
        if ($service.Status -ne "Running") {
            Write-Host "Starting MySQL service: $($service.Name)"
            try {
                Start-Service -Name $service.Name
                $service.WaitForStatus("Running", "00:00:45")
            } catch {
                Write-Host "Existing MySQL service could not be started. It will be re-created." -ForegroundColor Yellow
                & sc.exe delete $service.Name | Out-Host
                Start-Sleep -Seconds 3
                $service = $null
            }
        } else {
            return $service.Name
        }

        if ($service) {
            return $service.Name
        }
    }

    $mysqld = Get-MySqlExecutable -Executable "mysqld"
    if (-not $mysqld) {
        throw "mysqld.exe was not found. Make sure MySQL Server was installed by winget."
    }

    $binDir = Split-Path -Parent $mysqld
    $baseDir = Split-Path -Parent $binDir
    $serverName = Split-Path -Leaf $baseDir
    $configDir = Join-Path $env:ProgramData "MySQL\$serverName"
    $dataDir = Join-Path $configDir "Data"
    $configFile = Join-Path $configDir "my.ini"

    New-Item -ItemType Directory -Force -Path $configDir | Out-Null

    if (-not (Test-Path (Join-Path $dataDir "mysql"))) {
        Write-Host "Initializing MySQL data directory: $dataDir"
        New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
        & $mysqld --initialize-insecure "--basedir=$baseDir" "--datadir=$dataDir" --console
        if ($LASTEXITCODE -ne 0) {
            throw "MySQL data directory initialization failed. Exit code: $LASTEXITCODE"
        }
    }

    $mySqlConfig = @"
[mysqld]
basedir=$($baseDir.Replace('\', '/'))
datadir=$($dataDir.Replace('\', '/'))
port=3306
character-set-server=utf8mb4

[client]
default-character-set=utf8mb4
"@

    Write-Utf8NoBomFile -Path $configFile -Content $mySqlConfig

    Write-Host "Registering MySQL service: MySQL"
    & $mysqld "--defaults-file=$configFile" --install MySQL
    if ($LASTEXITCODE -ne 0) {
        Write-Host "mysqld service registration failed. Trying sc.exe fallback." -ForegroundColor Yellow
        $serviceBinaryPath = "`"$mysqld`" --defaults-file=`"$configFile`" MySQL"
        New-WindowsService -Name "MySQL" -DisplayName "MySQL" -BinaryPath $serviceBinaryPath
    }

    try {
        Start-Service -Name "MySQL"
        (Get-Service -Name "MySQL").WaitForStatus("Running", "00:00:45")
    } catch {
        $errorLogs = Get-ChildItem -LiteralPath $dataDir -Filter "*.err" -ErrorAction SilentlyContinue
        if ($errorLogs) {
            Write-Host "MySQL error log tail:" -ForegroundColor Yellow
            Get-Content -LiteralPath ($errorLogs | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName -Tail 80
        }

        throw "MySQL service failed to start. Check config file: $configFile"
    }

    return "MySQL"
}

function Invoke-MySqlRootSql {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Sql,

        [string]$Password
    )

    $mysql = Get-MySqlExecutable -Executable "mysql"
    if (-not $mysql) {
        throw "mysql.exe was not found."
    }

    $arguments = @("-u", "root", "--protocol=TCP")
    if ($Password) {
        $arguments += "--password=$Password"
    }
    $arguments += @("-e", $Sql)

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $mysql @arguments 1>$null 2>$null
        return ($LASTEXITCODE -eq 0)
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Initialize-MySql {
    Write-Step "Initializing MySQL root password and default database..."

    $serviceName = Ensure-MySqlService
    Write-Host "MySQL service is running: $serviceName"

    $createDatabaseSql = "CREATE DATABASE IF NOT EXISTS ``$($DefaultDatabase)`` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

    if (Invoke-MySqlRootSql -Password $MySqlRootPassword -Sql $createDatabaseSql) {
        Write-Host "MySQL root password already matches; database is ready."
        return
    }

    $setPasswordSql = @"
ALTER USER 'root'@'localhost' IDENTIFIED BY '$MySqlRootPassword';
CREATE DATABASE IF NOT EXISTS ``$($DefaultDatabase)`` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
FLUSH PRIVILEGES;
"@

    if (Invoke-MySqlRootSql -Sql $setPasswordSql) {
        Write-Host "MySQL root password was set to $MySqlRootPassword and database was created."
        return
    }

    throw "Could not set MySQL root password automatically. If this is an existing MySQL instance, verify the current root password or clean the old instance before retrying."
}

function Configure-NpmAndPnpm {
    Write-Step "Configuring npm / pnpm China registry mirror..."

    Assert-Command "npm"
    & npm config set registry $NpmRegistry
    if ($LASTEXITCODE -ne 0) {
        throw "npm registry configuration failed."
    }

    & npm install -g pnpm
    if ($LASTEXITCODE -ne 0) {
        throw "pnpm installation failed."
    }

    Refresh-Path
    Assert-Command "pnpm"
    & pnpm config set registry $NpmRegistry
    if ($LASTEXITCODE -ne 0) {
        throw "pnpm registry configuration failed."
    }
}

function Configure-MavenMirror {
    Write-Step "Configuring Maven Aliyun mirror..."

    $m2Path = Join-Path $env:USERPROFILE ".m2"
    $settingsPath = Join-Path $m2Path "settings.xml"
    New-Item -ItemType Directory -Force -Path $m2Path | Out-Null

    @"
<settings xmlns="http://maven.apache.org/SETTINGS/1.0.0"
          xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
          xsi:schemaLocation="http://maven.apache.org/SETTINGS/1.0.0 https://maven.apache.org/xsd/settings-1.0.0.xsd">
  <mirrors>
    <mirror>
      <id>aliyun-maven</id>
      <name>Aliyun Maven</name>
      <url>$MavenMirror</url>
      <mirrorOf>*</mirrorOf>
    </mirror>
  </mirrors>
</settings>
"@ | Out-File -LiteralPath $settingsPath -Encoding utf8 -Force

    Write-Host "Maven settings.xml written to: $settingsPath"
}

function Install-ClaudeCode {
    Write-Step "Installing Claude Code..."

    Assert-Command "npm"
    & npm install -g @anthropic-ai/claude-code
    if ($LASTEXITCODE -ne 0) {
        throw "Claude Code installation failed."
    }
}

function Show-Version {
    param(
        [string]$Name,
        [string]$Command,
        [string[]]$Arguments = @("--version")
    )

    Write-Host ""
    Write-Host "---- $Name ----"
    $cmd = Get-Command $Command -ErrorAction SilentlyContinue
    if (-not $cmd) {
        Write-Host "$Command was not found" -ForegroundColor Yellow
        return
    }

    & $Command @Arguments
}

Write-Title "Developer environment setup started"

Assert-Command "winget"
Configure-WingetMirror

Install-Git
Invoke-WingetInstall -Id "OpenJS.NodeJS.LTS" -Name "Node.js LTS" -CommandName "node"
Configure-NpmAndPnpm

Invoke-WingetInstall -Id "EclipseAdoptium.Temurin.17.JDK" -Name "JDK 17" -CommandName "java"
Install-Maven
Configure-MavenMirror

Install-MySql
Initialize-MySql

Install-ClaudeCode

Write-Step "Verifying environment..."
Refresh-Path

Show-Version -Name "Git" -Command "git"
Show-Version -Name "Node.js" -Command "node" -Arguments @("-v")
Show-Version -Name "npm" -Command "npm" -Arguments @("-v")
Show-Version -Name "pnpm" -Command "pnpm" -Arguments @("-v")
Show-Version -Name "Java" -Command "java" -Arguments @("-version")
Show-Version -Name "Maven" -Command "mvn" -Arguments @("-v")
$mysql = Get-MySqlExecutable -Executable "mysql"
if ($mysql) {
    Show-Version -Name "MySQL" -Command $mysql
} else {
    Show-Version -Name "MySQL" -Command "mysql"
}
Show-Version -Name "Claude Code" -Command "claude" -Arguments @("--version")

Write-Host ""
Write-Host "===================================" -ForegroundColor Green
Write-Host " Developer environment setup completed" -ForegroundColor Green
Write-Host "-----------------------------------" -ForegroundColor Green
Write-Host "MySQL user: root" -ForegroundColor Green
Write-Host "MySQL password: $MySqlRootPassword" -ForegroundColor Green
Write-Host "Default database: $DefaultDatabase" -ForegroundColor Green
$mysql = Get-MySqlExecutable -Executable "mysql"
if ($mysql) {
    $mysqlBin = Split-Path -Parent $mysql
    Write-Host "MySQL bin: $mysqlBin" -ForegroundColor Green
    Write-Host "Current shell PATH refresh: `$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')" -ForegroundColor Green
}
Write-Host "npm/pnpm registry: $NpmRegistry" -ForegroundColor Green
Write-Host "Maven mirror: $MavenMirror" -ForegroundColor Green
Write-Host "===================================" -ForegroundColor Green
