# ComfyUI 专栏图鉴

本站由三层组成，彼此解耦：

1. **采集层**（`atlas collect`）：手动运行时抓取 LoginAnonymous（UID 1454195719）B 站账号的所有动态（视频、cv 专栏、opus 图文、转发、纯文字等）并下载原图/封面到本地 `.originals/`，只更新专栏记录里的标题、时间与图片清单。
2. **解析层**（`atlas parse column <UID/专栏ID>` / `atlas parse image <文件>`）：解析图片里的 ComfyUI 工作流，把提示词、LoRA 用量、基础模型写回对应专栏的 JSON 记录。解析报错只出现在解析层输出和本地日志中，不会写入数据库。
3. **网页层**（`atlas publish` + `atlas build`）：只读取 `data/` 数据库，派生索引/搜索/预览图并构建静态站；首页默认开启“仅显示含工作流的”筛选，卡片显示“x 张带工作流 / 共 x 张”，并基于 GitHub 提交记录生成更新日志页；页面不显示任何解析状态或错误，空字段直接显示为空。

## 配置

- `atlas.yaml`：公开配置（B 站 UID、数据输出目录、媒体尺寸等）。
- `atlas.local.yaml`（已 gitignore）：本机配置，包含 `models.comfyui_root`（供解析层匹配本地 LoRA 文件名与 SHA256）。
- `site.config.yaml`：站点标题、语言与子路径 `base: /comfyui-column-atlas-site/`。

登录 Cookie 可选，通过环境变量 `BILIBILI_COOKIE` 提供，不会写入仓库。

## 常用命令

在站点仓库根目录执行（模板仓库在同级 `..\comfyui-column-atlas-template`）：

```powershell
$atlas = "..\comfyui-column-atlas-template\.venv\Scripts\atlas.exe"

# 采集：抓取自己 B 站账号的全部动态（视频/专栏/opus/转发/文字）并下载原图或封面
& $atlas collect --config atlas.yaml

# 解析：解析某个专栏的全部正文图并写回数据库（也可 --image 指定若干张图片按顺序对应）
& $atlas parse column 1454195719/53151660 --config atlas.yaml
# 解析全部专栏
& $atlas parse all --config atlas.yaml

# 发布 + 校验 + 构建 + 隐私扫描
& $atlas all --config atlas.yaml --template-dir ..\comfyui-column-atlas-template

# 手动一键：抓取并下载自己 B 站账号的全部动态 -> 交给解析层解析 -> 发布
# 只在本地手动运行，不放进 GitHub Actions，也不需要定时任务
& $atlas sync --config atlas.yaml
```

也可以直接在本机运行仓库根目录的手动脚本（效果等价于 `atlas sync` + `atlas all`）：

```powershell
.\sync.ps1
```

如果还想自动提交、推送并等待网站部署，运行：

```powershell
.\sync-and-push.ps1
```

它会在 `sync.ps1` 成功后暂存全部变更，根据新旧数据对比自动生成详细提交说明（新增/更新/删除的专栏、图片、工作流、LoRA 模型、媒体文件等），提交并推送到当前分支，随后等待 GitHub Actions 的 `deploy-pages` 工作流完成。可选参数：`-DryRun`（只运行并打印提交说明，不提交）、`-SkipPush`（只本地提交）、`-NoWatch`（推送后不等待部署）、`-SkipSync`（跳过同步，直接处理当前已有变更）、`-Note "说明"`（附加一行说明）。

构建结果在 `dist/`，可本地打开，例如访问 `http://localhost:4321/comfyui-column-atlas-site/`：

```powershell
python -m http.server 4321 --directory dist
```

## 数据库与手工编辑

- `data/articles/<uid>/<article_id>.json` 是网页数据库的唯一真源，可直接手工修改标题、提示词、LoRA 用量或基础模型，改完运行 `atlas publish` 或 `atlas all` 重新派生索引即可。
- 字段为空时直接留空：`prompt_entries: []`、`lora_usages: []`、`base_models: []`、`derivatives: null`。
- `data/articles.index.json`、`models.index.json`、`search/`、`manifest.json` 和 `public/media/` 由 `atlas publish` 从数据库与本地原图派生。

## 目录说明

| 路径 | 用途 |
| --- | --- |
| `data/` | 网页数据库与派生索引（提交） |
| `public/media/` | 生成的 WebP 预览图（每图一张，提交） |
| `.cache/`、`.originals/`、`logs/`、`dist/` | 本地缓存、原图、日志与构建产物（已忽略） |

## GitHub Actions

仅保留 `validate.yml`（校验已提交的数据、前端测试、构建与隐私扫描）和 `deploy-pages.yml`（把 `dist/` 部署到 GitHub Pages）；不包含任何抓取、解析或定时更新任务。

## 数据与版权

内容来自维护者自己的 B 站专栏与本地整理记录，保留文章标题、作者 UID、发布时间与原文链接。图片与专栏版权归原作者所有；原图仅保存在本地忽略目录，站点展示的是规范化生成并剥离元数据的单张 WebP 预览图。