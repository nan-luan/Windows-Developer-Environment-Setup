# Windows Developer Environment Setup

这是一个用于 Windows 的开发环境一键初始化脚本。项目当前核心文件是 `setup.ps1`，脚本会自动安装并配置常用开发工具、国内镜像源、MySQL 服务和基础数据库。

## 功能概览

- 配置 `winget` 为国内镜像源。
- 安装 Git for Windows。
- 安装 Node.js LTS。
- 配置 npm / pnpm 国内 registry，并全局安装 pnpm。
- 安装 JDK 17。
- 安装 Maven 3.9.15，并配置 Maven 阿里云镜像。
- 安装并初始化 MySQL。
- 创建默认数据库 `demo`。
- 设置 MySQL root 密码为 `123456`。
- 全局安装 Claude Code。
- 在脚本末尾输出各工具版本用于验证。

## 环境要求

- Windows 10 / Windows 11。
- PowerShell。
- 已安装并可用的 `winget`。
- 以管理员身份运行 PowerShell。
- 可以访问脚本中配置的下载源和镜像源。

## 快速开始

在项目目录中，以管理员身份打开 PowerShell，然后执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1
```

脚本运行完成后，会输出 Git、Node.js、npm、pnpm、Java、Maven、MySQL 和 Claude Code 的版本信息。

## 默认配置

主要配置集中在 `setup.ps1` 顶部，可以按需修改：

```powershell
$MySqlRootPassword = "123456"
$DefaultDatabase = "demo"
$NpmRegistry = "https://registry.npmmirror.com"
$MavenMirror = "https://maven.aliyun.com/repository/public"
$WingetMirror = "https://mirrors.ustc.edu.cn/winget-source"
$GitVersion = "2.54.0"
$MavenVersion = "3.9.15"
```

如果用于正式环境，建议先修改 MySQL root 密码。

## 安装内容

| 工具 | 说明 |
| --- | --- |
| Git | 通过 Git for Windows 安装包安装 |
| Node.js LTS | 通过 winget 安装 |
| npm / pnpm | 配置 npm registry，并全局安装 pnpm |
| JDK 17 | 通过 Eclipse Temurin JDK 17 安装 |
| Maven | 下载 Maven 压缩包后解压并配置 `MAVEN_HOME` |
| MySQL | 通过 winget 安装并注册 Windows 服务 |
| Claude Code | 通过 npm 全局安装 |

## MySQL 信息

脚本会尝试创建或启动 MySQL 服务，并初始化默认配置：

```text
用户: root
密码: 123456
默认数据库: demo
端口: 3306
字符集: utf8mb4
```

如果本机已经存在 MySQL 实例，脚本会优先复用现有安装。若现有 MySQL root 密码不是脚本中的默认密码，初始化数据库步骤可能失败，需要手动确认当前 root 密码或清理旧实例后重试。

## 项目结构

```text
.
├── README.md
└── setup.ps1
```

## 常见问题

### 必须使用管理员权限吗？

是。脚本需要安装软件、写入系统环境变量、创建 Windows 服务，因此必须以管理员身份运行。

### 运行后当前终端找不到新命令怎么办？

脚本内部会刷新当前进程的 PATH，但部分工具安装后仍可能需要重新打开 PowerShell。可以重新打开终端后再执行：

```powershell
git --version
node -v
npm -v
pnpm -v
java -version
mvn -v
mysql --version
claude --version
```

### winget 源配置失败怎么办？

可以先确认 winget 是否可用：

```powershell
winget --version
winget source list
```

如果源异常，可以手动恢复或更新 winget 源后再运行脚本。

### MySQL 服务启动失败怎么办？

可以检查 Windows 服务中是否已有 MySQL 相关服务，或查看脚本输出的 MySQL 错误日志路径。常见原因包括旧 MySQL 实例残留、端口 `3306` 被占用、数据目录权限异常等。

## 注意事项

- 脚本会修改系统级环境变量。
- 脚本会配置 npm、pnpm 和 Maven 的默认镜像源。
- 脚本中包含默认 MySQL root 密码，请不要直接用于生产环境。
- 如果网络环境无法访问配置的镜像源，下载或安装步骤可能失败。

## 开源许可

本项目采用 MIT License 开源，详见 [LICENSE](./LICENSE)。
