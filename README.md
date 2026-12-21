# ComfyUI 专栏图鉴（纯本地版）

本站是一个纯本地的静态图鉴：从隔壁本地归档目录读取 `清单.json` 与 `专栏.md` / `正文_XX.png`，在本机完成元数据解析、模型匹配、WebP 预览图生成与静态构建。除专栏与图片的来源链接外，运行过程不访问在线接口、不需要 Cookie；不做在线 C 站匹配，页面上的 C 站搜索链接仅按模型名推算并附免责声明。

## 配置

- `atlas.yaml`：公开配置（数据输出目录、媒体尺寸、模型匹配等）。
- `atlas.local.yaml`（已 gitignore）：本机配置，包含预爬取归档目录 `sources.local.root` 与 `models.comfyui_root`。
- `site.config.yaml`：站点标题、语言与子路径 `base: /comfyui-column-atlas-site/`（本地预览时该路径同样可访问）。

可用环境变量 `ATLAS_LOCAL_ROOT` 临时覆盖归档目录。

## 本地构建

模板仓库与本仓库同级（`..\comfyui-column-atlas-template`）：

```powershell
$atlas = "..\comfyui-column-atlas-template\.venv\Scripts\atlas.exe"
& $atlas update --config atlas.yaml
& $atlas validate --config atlas.yaml
& $atlas build --config atlas.yaml --template-dir ..\comfyui-column-atlas-template
& $atlas privacy-scan --root . --config atlas.yaml
```

构建结果在 `dist/`，可用任意静态文件服务器本地打开，例如访问 `http://localhost:4321/comfyui-column-atlas-site/`：

```powershell
python -m http.server 4321 --directory dist
```

## 目录说明

| 路径 | 用途 |
| --- | --- |
| `data/` | 生成的脱敏公开 JSON（本机生成，不依赖 Actions） |
| `public/media/` | 生成的缩略图与预览图 |
| `state/` | 增量状态 |
| `.cache/`、`.originals/`、`logs/`、`dist/` | 本地缓存、原图、日志与构建产物（已忽略） |

## GitHub Actions

仅保留 `validate.yml`（校验已提交的本地数据与构建）和 `deploy-pages.yml`（把 `dist/` 部署到 GitHub Pages）；不再包含任何抓取或定时更新任务，数据更新仍然完全在本地完成。

## 数据与版权

内容来自本地保存的 ComfyUI 专栏归档，保留文章标题、作者 UID、发布时间与原文链接。图片与专栏版权归原作者所有；原图仅保存在本地忽略目录，站点展示的是规范化生成的 WebP 缩略图与预览图。