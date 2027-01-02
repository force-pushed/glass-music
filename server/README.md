# Glass Music 更新服务器部署包

用你自己的服务器（阿里云 ECS 等）给 Glass Music 提供「检查更新 + 本地下载 IPA」。App 内置了默认服务器地址，部署好下面这套后，检查更新与下载都走你的服务器，不再依赖 GitHub。

> App 内置的优先更新地址为 `https://glassmusic.xin/glassmusic/update.json`，旧地址 `http://8.163.69.242/glassmusic/update.json` 保留给旧客户端与回退；二者不可用时再回退 GitHub Releases。更新服务与官网根路径分别管理：本次流程只维护更新目录，官网仍暂停。

## 文件

| 文件 | 用途 |
|---|---|
| `publish_update.py` | 扫描目录里的 IPA（当前命名为 `GlassMusic-<build>-v<version>-unsigned.ipa`，也兼容旧的 `GlassMusic-*-unsigned.ipa`），自动读取版本/构建号，生成 `update.json` |
| `deploy.py` / `deploy_payload.py` | CI 严格主机指纹、暂存校验、原子发布、双端公网完整验证；手动官网仅同步静态文件 |
| `test_deploy.py` | 无网络部署单元测试 |
| `nginx-glassmusic.conf` | nginx 站点配置示例（静态文件 + 禁止缓存 JSON） |
| `notes.txt.example` | 更新说明示例，复制为 `notes.txt` 后修改 |

## 快速部署（阿里云 ECS，以 Ubuntu 为例）

1. 通过 SSH 登录服务器（用你自己的阿里云账号 / 密钥，不需要把密码给任何人）。

2. 安装 nginx 与 python3：

   ```bash
   sudo apt update && sudo apt install -y nginx python3
   ```

   Alibaba Cloud Linux / CentOS 用：

   ```bash
   sudo yum install -y nginx python3
   ```

3. 创建站点目录，把 IPA 和本部署包里的文件传上去（本地电脑执行，IP 换成你的公网 IP）：

   ```bash
   scp GlassMusic-280-v0.1.10-unsigned.ipa root@<公网IP>:/tmp/
   scp publish_update.py nginx-glassmusic.conf root@<公网IP>:/tmp/
   ```

   登录服务器后：

   ```bash
   # 注意是两层 glassmusic：nginx 示例是 root /var/www/glassmusic + location /glassmusic/，
   # 所以 URL /glassmusic/update.json 对应磁盘上的 /var/www/glassmusic/glassmusic/update.json。
   # 少一层会传成功但公网仍是旧包（update.json 404 或指向旧版本）。
   sudo mkdir -p /var/www/glassmusic/glassmusic
   sudo mv /tmp/GlassMusic-280-v0.1.10-unsigned.ipa /var/www/glassmusic/glassmusic/
   sudo cp /tmp/publish_update.py /var/www/glassmusic/glassmusic/
   ```

4. 生成 `update.json`（把 `BASE_URL` 换成你的公网地址；如果用域名就写域名）：

   ```bash
   cd /var/www/glassmusic/glassmusic
   sudo python3 publish_update.py \
     --dir /var/www/glassmusic/glassmusic \
     --base-url http://<公网IP>/glassmusic \
     --notes "修复若干问题"
   ```

   脚本会输出类似 `wrote /var/www/glassmusic/glassmusic/update.json: version=2.1.6 build=63 ...`。
   传完用 `curl http://<公网IP>/glassmusic/update.json` 确认 `version`/`build` 已是新值。

5. 配置 nginx：

   ```bash
   sudo cp /tmp/nginx-glassmusic.conf /etc/nginx/conf.d/glassmusic.conf
   sudo sed -i 's/your-server-ip-or-domain/<公网IP或域名>/g' /etc/nginx/conf.d/glassmusic.conf
   sudo nginx -t && sudo systemctl enable --now nginx && sudo systemctl reload nginx
   ```

6. 在阿里云控制台 → ECS 实例 → 安全组 → 入方向，放行 TCP 80（若以后上 HTTPS 再放行 443）。

7. 验证：

   ```bash
   curl http://<公网IP>/glassmusic/update.json
   curl -I http://<公网IP>/glassmusic/GlassMusic-280-v0.1.10-unsigned.ipa
   ```

8. 验证：App 里「我的 → 设置 → 检查更新」应能看到当前版本；App 启动 2.5 秒后也会自动请求这台服务器。

## 以后发新版

日常发版：打 `v*` 标签后 IPA 工作流构建、发布 GitHub Release，然后使用现有仓库 Secret `GLASSMUSIC_SSH_KEY` 顺序发布：

- 主站香港 `glassmusic-deploy@47.243.53.7`，目录 `/var/www/glassmusic/glassmusic`，Manifest 的 `ipa_url` 使用 `https://glassmusic.xin/glassmusic`。
- 广州旧客户端兼容镜像 `root@8.163.69.242`，相同更新目录，Manifest 的 `ipa_url` 仍使用 `http://8.163.69.242/glassmusic`（不会改旧机 nginx、证书或重启服务）。

`server/deploy.py` 固定两台主机 ED25519 指纹，以 `StrictHostKeyChecking=yes` 验证，禁止自动信任新主机。上传使用目标目录内部的独立私有暂存目录，校验 IPA 与 Manifest 的 SHA-256，并通过 `server/deploy_payload.py` 在同一文件系统先原子重命名 IPA、最后原子替换 Manifest；错误校验、旧于当前的构建号或同名异内容 IPA 均拒绝更新。主站及旧镜像各自都从公网完整下载 IPA 验证 SHA-256 和 Manifest 原文，主站成功后才操作镜像。若镜像失败，保留已验证主站并将工作流标记失败，可重试；已存在的同名同内容包可安全重试。
手动 IPA 工作流的 `deploy_to_server` 默认关闭（只出包、不更新任一服务器）；仅手动明确开启或推送发布标签才执行部署。

官网 `Site` 工作流保持手动、默认不部署。明确开启时仅使用香港受限账号同步 `site/index.html`、`site/manifest.webmanifest`、`site/assets/`，不会接触嵌套的 `glassmusic/`、证书、DNS、防火墙、Nginx 或改变官网暂停状态。原有静态资源中不冲突的文件予以保留；首次根用户所有的旧 assets 目录可能无法由受限账号删除，旧目录在私有暂存目录内保留作为回滚备份，由管理员独立核查后清理。

本地验证（不联网、不部署）：
```bash
python3 -m unittest discover -s server -p 'test_deploy*.py'
```

手动更新（脚本兜底）步骤：

1. 把新的 `GlassMusic-<build>-v<version>-unsigned.ipa` 上传到 `/var/www/glassmusic/glassmusic/`（与 `update.json` 同目录）；
2. 重新执行第 4 步的 `publish_update.py`（也可加 `--notes-file notes.txt` 写更新说明）；
3. App 里「检查更新」即可看到新版本并本地下载，下载完成会弹出系统分享面板。

> 建议用脚本更新 `update.json` 而不是手改：脚本从 IPA 的 Info.plist 读取真实版本与构建号，避免版本/构建号写错导致 App 判断为已是最新。

## 关于域名与备案

- 直接用 `http://<公网IP>` 访问通常不需要域名；
- 如果使用域名并且服务器在中国大陆，80/443 端口对外提供网页服务需要 ICP 备案；未备案可先用 IP，或在安全组放行一个非 80 端口（例如 8080）并把地址写成 `http://<公网IP>:8080/glassmusic/update.json`；
- 需要 HTTPS 时，备案域名可用 `sudo apt install -y certbot python3-certbot-nginx && sudo certbot --nginx -d 你的域名`，之后 App 里改用 `https://` 地址；本站域名部署（见 `server/nginx-glassmusic-domain.conf`）的更新地址 `https://glassmusic.xin/glassmusic/update.json` 在 DNS + 证书配置完成并上线后生效（旧 HTTP IP 地址继续保留给老版本 App）。

## App 端 JSON 格式（脚本自动生成）

```json
{
  "version": "0.1.10",
  "build": 280,
  "name": "GlassMusicv0.1.10",
  "ipa_url": "http://8.163.69.242/glassmusic/GlassMusic-280-v0.1.10-unsigned.ipa",
  "ipa_name": "GlassMusic-280-v0.1.10-unsigned.ipa",
  "notes": "修复若干问题"
}
```

App 同时兼容 GitHub Releases 格式（`tag_name` + `assets`）或 Releases 数组；这里用简化格式即可。
## 香港主站切换与回滚

- `nginx-glassmusic-hongkong.conf` 仅提供两个域名的应用更新、IPA、网关 health/relay 路径；HTTP 对这些路径跳 HTTPS，根路径及其他官网路径继续返回 404。保留当前 IP-only HTTP vhost，不启用官网或 8443。
- 专用发布用户 `glassmusic-deploy` 密码锁定、无 sudo，唯一现有 CI ED25519 公钥使用 `restrict`；只有发布目录组权限。证书私钥、网关配置和迁移备份不可读。
- 当前 Let's Encrypt 证书覆盖 `glassmusic.xin` 和 `www.glassmusic.xin`，2027-03-24 06:57 UTC 到期。续期由管理员独立维护并测试，不能通过静态站点发布工作流修改证书或启用官网。
- DNS 两条 A（@、www）保持 TTL 600 秒，旧服务器持续服务、自动发布保留旧 HTTP 镜像。需要回退时，将两条 A 指回旧 IP 8.163.69.242，确保新旧 manifest/IPA 一致；不要删除旧机、归档或备份。必要时回退对应部署流程提交。
