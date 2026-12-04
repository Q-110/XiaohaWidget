# 小哈智电 iOS App

独立 iOS 原生应用与桌面中号小组件，适用于 **GitHub Actions 云端打包 + SideStore 手机端签名安装**，最低支持 iOS 17。

## 功能概览

- **电池总览首页**：两列两行展示电量、总电压、电流、压差；下方默认展开 20 串单体电压（4 列 × 5 行），最高单体暖橙色标「最高」，最低单体蓝色标「最低」，并列全标，全等时统一显示 `0 mV`，缺值留空且串号不前移。
- **左手单手采集**：底部固定「手动刷新」与「开始采集 / 结束采集」，滚动到第 20 串仍可一键刷新并保持滚动位置；前台采集期间保持亮屏、每秒尝试拉取状态，任意业务读数变化即落盘保存，退后台或停止后结束轮询。
- **采集记录与旧记录导入**：支持按次与按时间点回看压差和 20 串电压，支持导入从 Scriptable 导出的旧骑行目录或 JSON 文件。
- **桌面中号小组件**：保留蓝色玻璃与右侧透明四格，点电量圆环或时间打开电池总览，点右下角箭头原地刷新。

## 1. 使用 GitHub Actions 打包 IPA

1. 在 GitHub 新建仓库（建议私有仓库；公有仓库同样安全，`.gitignore` 已忽略本地旧脚本与凭证）。
2. 可选：在仓库 `Settings → Secrets and variables → Actions` 新增 `XIAOHA_AES_KEY` 和 `XIAOHA_SIGN_KEY`（也可以不填，装好 App 后在手机上导入旧 Scriptable 脚本即可自动提取）。
3. 将本目录推送到 `main` 分支，或在 GitHub 的 `Actions → Build XiaohaBattery IPA` 点击 **Run workflow**。
4. 构建完成后，在运行记录底部的 **Artifacts** 下载 `XiaohaBattery-ipa`，解压得到 `XiaohaBattery.ipa`。

## 2. 使用 SideStore 安装到 iPhone

1. 将 `XiaohaBattery.ipa` 传到 iPhone，在 **SideStore** 中点击 `+` 选择安装。
2. 当 SideStore 提示如何处理 App Extensions 时，选择 **保留扩展（Keep App Extensions）**，以便同时安装桌面小组件并分配共享 App Group。
3. 首次打开 **小哈智电**，点击左上角设置按钮或「导入小哈凭证」：
   - 若构建时未配置密钥，点「从 Scriptable 脚本提取电池与密钥」选中原来的脚本即可自动填入。
   - 复制小程序电池请求体后点「粘贴小程序原始请求体」，或手动填写电池编号、Token 和 Ticket，点右上角「保存」。
4. 在 iPhone 桌面长按空白处添加「小哈智电」中号小组件。
