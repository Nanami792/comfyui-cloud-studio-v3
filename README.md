# ComfyUI Cloud Studio v3

面向 Google Colab（L4 24GB / A100 40GB / A100 80GB）的极简 2 格云端 ComfyUI 一键影画室，配套通用 PowerShell 7 远程调度客户端。

## 功能亮点

- **Krea 2**：多画风插画、电影胶片与微缩景观，支持官方 `retroanime` / `softwatercolor` / `rainywindow` / `style_reference` 风格 LoRA，以及新增 **12 步原生 1080p 二次元 F4/F1 多 LoRA 配方**与**酷飒/氛围/巨物巨构风格 LoRA**（`ENABLE_KREA2_ANIME_LORAS = True` 自动拉取 13 颗免鉴权公开 LoRA + CLI `-Preset anime_f4` / `anime_f1`）。
- **MOSS-Image**：无塑料感写实人像与精准中文排版（支持大段中文招牌/海报文字）。
- **MiniMax H3 全家桶**：
  - `H3-Image`：6 步文生图与多参考图融合编辑；
  - `H3-FL2VA`：首尾帧过渡生成有声视频（24 fps 画面 + 原生立体声）；
  - `H3-Ref2VA`：多参考图角色/画风一致有声视频。
- **RMBG-2.0 透明抠图**：独立发丝级抠图模式，也支持在 `krea2` / `moss` / `h3-image` 后通过 `-Cutout` 一键串联输出 Alpha 透明通道 PNG。
- **4x 高清放大**：原生 `UpscaleModelLoader` + `ImageUpscaleWithModel`，预置 `4x-UltraSharp.pth`（写实/通用锐化）与 `RealESRGAN_x4plus_anime_6B.pth`（二次元插画专用），零插件冲突。
- **RIFE 视频补帧**：集成 `ComfyUI-Frame-Interpolation`（`RIFE VFI`），安装依赖时自动屏蔽 `torch` / `cupy` 等核心包，防止破坏 Colab 主环境。
- **SeedVR2 一步扩散超分**：集成 `ComfyUI-SeedVR2_VideoUpscaler`，支持按 GPU 显存自动分档：
  - `VRAM <= 26 GB`（如 L4 24GB）：自动拉取 **3B FP8**（`seedvr2_ema_3b_fp8_e4m3fn.safetensors`）；
  - `VRAM > 26 GB`（如 A100 40GB / 80GB）：自动拉取 **7B FP16**（`seedvr2_ema_7b_fp16.safetensors`）；
  - 均搭配 `ema_vae_fp16.safetensors`。
- **免费画风锁（开源二次元底模 + 自定义画风 LoRA 槽位 + IP-Adapter 单图风格参考）**：
  - `ENABLE_ANIME_SDXL = True`：自动下载公开开源二次元底模 `NoobAI-XL-v1.1.safetensors`（约 7.11 GB / 6.62 GiB，标准 eps-pred SDXL，兼容主流 Illustrious / NoobAI / SDXL 画风 LoRA），并自动挂载 `AI_Models/custom_style_loras` → `ComfyUI/models/loras/custom_style_loras` 自定义画风 LoRA 槽位；
  - `ENABLE_STYLE_REF = True`：集成 `cubiq/ComfyUI_IPAdapter_plus`，拉取 SDXL 风格适配器 `ip-adapter-plus_sdxl_vit-h.safetensors` 与官方配套编码器 `CLIP-ViT-H-14-laion2B-s32B-b79K.safetensors`，塞入 1 张画风母图即可免训练迁移并保持画风一致。
- **工程可靠性加固**：
  - **原子断点校验 + 空间预检**：基于 `.aria2` 与 `.downloading` 状态标记防止半截坏包被误判为已缓存，下载前校验剩余磁盘空间；
  - **CUDA 12.x & SM 算力自动分档**：自动识别 GPU 算力（`SM >= 8.9` 原生 FP8、`SM >= 7.5` + `CUDA >= 12` 使用 `int8_convrot`）与 `A100_80G_FULL` / `A100_40G_BALANCED` / `L4_24G_QUANT` 精度档位；
  - **冷启动快启与自愈**：`FAST_BOOT_SKIP_UPDATE = True` 配合 `.cloud_studio_deps_ok` 标记，重连时跳过冗余 `git pull` / `pip install`；
  - **可选 SageAttention 加速**：安全尝试安装，失败时自动回退默认注意力机制，绝不阻断启动；
  - **稳隧道 + Drive URL 自动同步**：默认 `cloudflared_http2` 隧道（可选 `pinggy_443`），支持断线自动清理重连，并将最新公网 URL 同步写入 Google Drive `AI_Models/comfy_tunnel_url.txt`。

---

## 目录结构

```text
comfyui-cloud-studio-v3/
├── ComfyUI_CloudStudio_Clean_v3.ipynb   # Colab 极简 2 格启动笔记本
├── scripts/
│   └── cloud_studio.ps1                 # PowerShell 7 通用远程调度 CLI
├── README.md
├── LICENSE
└── .gitignore
```

---

## Colab 快速上手 3 步

1. **导入笔记本并选择 GPU**  
   将 [`ComfyUI_CloudStudio_Clean_v3.ipynb`](./ComfyUI_CloudStudio_Clean_v3.ipynb) 上传到 Google Colab，在菜单栏 `代码执行程序 -> 更改运行时类型` 中选择 **L4** 或 **A100** GPU。

2. **运行 Cell 1（挂载与下载模型）**  
   按需勾选模型开关后点击运行。首次使用 `STORAGE_MODE = "drive_cache"` 会挂载 Google Drive，并将权重缓存至 `MyDrive/AI_Models/`；之后每次重开实例会自动 0 秒软链复用缓存。

3. **运行 Cell 2（启动 ComfyUI 与隧道）**  
   Cell 2 会根据显存自动选择启动参数并执行节点/模型自检，随后拉起 `cloudflared_http2` 隧道并打印类似 `https://<tunnel-id>.trycloudflare.com` 的公网地址（同时同步写入 `MyDrive/AI_Models/comfy_tunnel_url.txt`）。保持 `KEEP_ALIVE_SPIN = True` 可防止 Colab 因空闲被回收，亦可在本地用 CLI 远程调用。

---

## L4 vs A100 显存建议与开关说明

### 1. 显存分档建议

| GPU 型号 | `PRECISION_MODE="auto"` 对应档位 | Cell 2 默认 `VRAM_GUARD_MODE` | SeedVR2 自动档位 | 使用建议 |
| :--- | :--- | :--- | :--- | :--- |
| **L4 (24 GB)** | `L4_24G_QUANT`（优先 FP8 / INT8 / W4A8 量化权重） | `--lowvram --cache-none` | **3B FP8**（约 3.2 GB） | 建议配合客户端默认 `/free` 机制，切换模型前卸载显存；若 Drive 空间紧张，按需关闭暂不用的模型开关。 |
| **A100 (40 GB)** | `A100_40G_BALANCED`（量化 UNET + FP8/W4A8 CLIP） | `--cache-none` | **7B FP16**（约 15.4 GB） | 兼顾速度与画质，适合跑 Krea 2、MOSS-Image 与 MiniMax H3 768p/704p 视频。 |
| **A100 (80 GB)** | `A100_80G_FULL`（全量 BF16 权重；Krea 2 默认改用 `int8_convrot + fp8_scaled` 避开 cu130 彩噪 Bug） | `--cache-lru 1`（可选 `A100_80G_HIGHVRAM`） | **7B FP16**（约 15.4 GB） | 显存充裕，可开启 `HIGHVRAM` 或客户端 `-KeepVram` 显著提速批量出图。 |

### 2. Cell 1 常用开关

- `STORAGE_MODE`：`drive_cache`（缓存到 Google Drive `AI_Models/`，重开复用）或 `colab_local_fast`（仅用 Colab 本地高速盘，不强制挂载 Drive）。
- `FAST_BOOT_SKIP_UPDATE`：设为 `True` 时，若检测到 ComfyUI 与插件的 `.cloud_studio_deps_ok` 标记完整，跳过更新与依赖重装以缩短冷启动耗时。
- `ENABLE_SAGE_ATTENTION`：可选开启 SageAttention 加速（安装或启动失败会自动回退默认注意力）。
- 模型与功能开关：`INSTALL_KREA2_TURBO`、`INSTALL_KREA2_STYLE_LORAS`、`ENABLE_KREA2_ANIME_LORAS`、`INSTALL_MOSS_IMAGE`、`INSTALL_H3_FL2VA`、`INSTALL_H3_REF2VA`、`INSTALL_H3_IMAGE`、`INSTALL_H3_TURBO_LORAS`、`INSTALL_RMBG_CUTOUT`、`ENABLE_UPSCALE`、`ENABLE_VFI_RIFE`、`ENABLE_SEEDVR2`、`ENABLE_ANIME_SDXL`、`ENABLE_STYLE_REF`。

### 3. Cell 2 常用开关

- `TUNNEL_MODE`：默认 `cloudflared_http2`（稳定性好），备选 `pinggy_443`。
- `VRAM_GUARD_MODE`：默认 `auto` 自动匹配显存策略，也可手动强制指定。
- `KEEP_ALIVE_SPIN`：设为 `True` 后每 15 秒检查隧道健康并在断线时自动重连，每 5 分钟打印一次显存心跳。

---

## 免费画风锁：开源二次元底模 + 自定义画风 LoRA 槽位 + IP-Adapter 单图风格参考

无需额外付费训练 LoRA，v3 内置「1+2 免费画风锁」方案（均带独立开关，且在 Cell 2 启动自检中自动校验节点与权重完整性）：

1. **开源二次元 SDXL 底模 + 自定义画风 LoRA 槽位（`ENABLE_ANIME_SDXL = True`）**
   - 自动拉取 `Laxhar/noobai-XL-1.1` 的 `NoobAI-XL-v1.1.safetensors`（约 7.11 GB / 6.62 GiB，标准 `epsilon` 预测 SDXL，开箱即用，兼容主流 Illustrious / NoobAI / SDXL 画风 LoRA），软链至 `ComfyUI/models/checkpoints/NoobAI-XL-v1.1.safetensors`。
   - 自动创建 `CACHE_ROOT/custom_style_loras`（`drive_cache` 下对应 Google Drive `MyDrive/AI_Models/custom_style_loras`）并软链至 `ComfyUI/models/loras/custom_style_loras`。将匹配底模架构的 `.safetensors` 画风 LoRA 放入该目录，即可在 ComfyUI `LoraLoader` / `LoraLoaderModelOnly` 中直接选择 `custom_style_loras/<文件名>.safetensors`（请勿跨架构混用）。
2. **单图风格参考 IP-Adapter Plus（`ENABLE_STYLE_REF = True`）**
   - 自动安装 `cubiq/ComfyUI_IPAdapter_plus`，拉取 SDXL 强力风格适配器 `ip-adapter-plus_sdxl_vit-h.safetensors`（软链至 `ComfyUI/models/ipadapter/`）与官方配套编码器 `CLIP-ViT-H-14-laion2B-s32B-b79K.safetensors`（软链至 `ComfyUI/models/clip_vision/`）。
   - 在 ComfyUI 中按 `CheckpointLoaderSimple (NoobAI-XL-v1.1)` → `IPAdapterUnifiedLoader (preset="PLUS (high strength)")` → `IPAdapterAdvanced (weight_type="style transfer" 或 "style transfer precise", weight=0.6~0.85)` 接入 1 张画风母图，即可免训练迁移并保持画风、配色与笔触一致。

---

## PowerShell CLI 使用示例

> 环境要求：**PowerShell 7+**（`pwsh`）与系统自带 `curl.exe`。

### 1. 连通检查与显存管理

```powershell
# 首次传 -Server 会自动缓存到 scripts/last_server.txt，后续同轮命令可省略 -Server
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Server https://<tunnel-id>.trycloudflare.com -Mode status

# 手动清空云端显存并查看剩余 VRAM / RAM
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode free
```

### 2. MOSS-Image 写实人像 / 中文排版

```powershell
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode moss `
  -Width 1024 -Height 1360 -Steps 30 -Cfg 4.5 `
  -Prompt "电影感写实摄影，雨夜街边咖啡馆橱窗前站着一位青年，霓虹灯牌清晰写着「深夜热可可」" `
  -OutFile .\moss_portrait.png

# 加 -Cutout 可在出图后自动串联 RMBG-2.0 输出透明底 PNG
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode moss `
  -Width 1024 -Height 1360 -Steps 30 -Cfg 4.5 -Cutout `
  -Prompt "站姿全身像，干净浅灰棚拍背景，自然光影" `
  -OutFile .\moss_cutout.png
```

### 3. Krea 2 多画风插画

```powershell
# 裸底座出图（画风跨度最大，热机约 30~60 秒/张）
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode krea2 `
  -Width 1280 -Height 768 -Steps 8 `
  -Prompt "thick impasto oil painting of a misty coastal lighthouse at twilight, restrained dark shadows" `
  -OutFile .\krea2_oil.png

# 挂载普通风格 LoRA（可选：retroanime | softwatercolor | rainywindow）
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode krea2 `
  -Lora softwatercolor -LoraStrength 0.85 -Width 1024 -Height 1280 -Steps 8 `
  -Prompt "softwatercolor style, quiet botanical greenhouse after rain, sunlight beams" `
  -OutFile .\krea2_watercolor.png

# 挂载 style_reference 风格参考 LoRA（必须传 1~3 张参考图，走官方 QwenEditPlus + ModelSamplingFlux 管线；多图建议在 PowerShell 内用 & 直接调用）
& .\scripts\cloud_studio.ps1 -Mode krea2 `
  -Lora style_reference -LoraStrength 1.0 -RefImages @('.\style_ref1.png', '.\style_ref2.png') `
  -Width 1024 -Height 1024 -Steps 8 `
  -Prompt 'a quiet lakeside cabin at twilight' `
  -OutFile .\krea2_styleref.png

# 12 步原生 1080p 二次元 F4（六核华丽插画）/ F1（四核轻快小件利落）多 LoRA 配方
# 默认 1920x1088、12 steps、CFG 1.0、er_sde + simple；提交前自动校验 6/4 颗 LoRA 是否就位
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode krea2 `
  -Preset anime_f4 `
  -Prompt "anime illustration, stained glass greenhouse, translucent lace, crystal prism bokeh, golden rim light" `
  -OutFile .\krea2_anime_f4.png
```

> **Krea 2 社区风格 LoRA 目录（`AI_Models/custom_style_loras/krea2/`）**：
> - 开启 `INSTALL_KREA2_TURBO = True` 且 `ENABLE_KREA2_ANIME_LORAS = True` 时，Cell 1 会自动下载已验证免鉴权公开直链的 **13 颗** LoRA：
>   - **F4/F1 二次元配方（4 颗）**：`tekito_midori_k2_c1-st6000.safetensors`、`z3zz4-k2-5_c1-st6000.safetensors`、`Yoneyama_Mai_Krea2.safetensors`、`Krea2_AnimeColor_NeonCrystalArt.safetensors`。
>   - **酷飒 / 氛围 / 巨物巨构风格（9 颗）**：
>     - `Cyberpunk_Edgerunners_Krea2.safetensors`（扳机社锋利赛博风，触发词 `edgrnrs_style`）
>     - `Steel_Horizons_Mecha_Krea2.safetensors`（硬核机甲/重科幻概念风，无触发词）
>     - `Krea2Rella_c1-st8000.safetensors`（Rella 唯美强逆光/星尘光斑，无触发词）
>     - `KREA_MIDJ_1.safetensors`（Midjourney 电影级构图与氛围，无触发词）
>     - `light_c1-st2000.safetensors`（白艺术光影，低污染控场补光，无触发词）
>     - `si_(wooupp)_000001000.safetensors`（清淡少女 × 写实都市夜景微梦核，无触发词）
>     - `VisualSciFiMinimalism_v1_Krea2.safetensors`（极简野兽派巨构科幻、《沙丘》/《银翼杀手2049》体积雾巨塔压迫感，触发词 `Devastator2049`，可搭 `monumental scale, brutalist architecture, volumetric fog`，推荐权重 `0.7–1.2`，甜点 `1.0`）
>     - `Krea2_BigCities_Colossal.safetensors`（穿云巨城与高空远眺的巨型城市尺度感，触发词 `bgctysint`，推荐权重 `1.0–1.3`）
>     - `Dystopian_Future_Architecture_Krea2.safetensors`（反乌托邦超巨型摩天楼群与压迫感天际线，触发词 `Dystopian Future`，推荐权重 `0.8–1.25`）
> - 另外 **2 颗** F4/F1 配方 LoRA 暂无免登录公开直链，请自行下载后手动放入 `MyDrive/AI_Models/custom_style_loras/krea2/`：
>   - `Krea2_Lumen.safetensors`（F4 权重 `0.70` / F1 权重 `0.75`，F4 与 F1 均需要）
>   - `coria_krea2.safetensors`（F4 权重 `0.28`，仅 F4 需要，F1 可不放）
> - Cell 2 启动自检会自动统计 F4（`X/6`）与 F1（`Y/4`）的就位数量与缺失清单，并核验上述 9 颗额外酷飒/氛围/巨物巨构风格 LoRA 及 `krea2/` 目录下用户自放 LoRA（如 `Endfield_krea2.safetensors` 等）的就位状态；提示词建议多写透光材质与强光源，**Turbo `CFG 1.0` 下严禁在正向词中写 `no / without / zero` 类否定词**。

### 4. MiniMax H3-Image 多图融合 / 编辑

```powershell
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode h3-image `
  -RefImages @(".\moss_cutout.png", ".\krea2_oil.png") `
  -Width 1280 -Height 704 -Steps 6 `
  -Prompt "将第一张图的人物自然融入第二张图海岸灯塔的黄昏光影中，保持人物五官与服饰一致" `
  -OutFile .\h3_merged.png
```

### 5. MiniMax H3 有声视频（FL2VA 首尾帧 / Ref2VA 参考图）

```powershell
# FL2VA 首尾帧过渡 + 原生立体声（LastFrame 可选）
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode h3-fl2va `
  -FirstFrame .\start.png -LastFrame .\end.png `
  -Width 1280 -Height 704 -Seconds 3 -Steps 8 `
  -Prompt "镜头缓缓推近，海风吹起衣角，伴随海浪与海鸥环境音" `
  -TimeoutSec 1200 `
  -OutFile .\fl2va_clip.mp4

# Ref2VA 参考图生视频 + 原生立体声
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode h3-ref2va `
  -RefImages @(".\char_ref.png") `
  -Width 1280 -Height 704 -Seconds 3 -Steps 4 `
  -Prompt "角色在暖色咖啡馆中微笑转身端起咖啡杯，轻柔原声木吉他背景音" `
  -TimeoutSec 1200 `
  -OutFile .\ref2va_clip.mp4
```

### 6. RMBG-2.0 单独透明抠图

```powershell
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode rmbg `
  -InputImage .\source.png `
  -OutFile .\source_transparent.png
```

### 7. 可选代理参数

脚本默认直连网络。若本地环境需要通过代理访问 `trycloudflare.com` 隧道，可按需传入 `-Proxy`：

```powershell
pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode status -Proxy "http://127.0.0.1:10808"
```

---

## 关键避坑指南

1. **MiniMax H3 视频宽高必须是 32 的整数倍**  
   - 推荐分辨率：`1280x704`（横屏高清）、`1024x576`（轻快横屏）、`768x768`（方图）、`704x1280`（竖屏）。  
   - **严禁使用 `1280x720`**（`720` 不是 `32` 的倍数，会触发 `patchify shape` 报错；客户端脚本也会提前拦截提示）。

2. **切换大模型前先清显存**  
   - 客户端脚本默认在每次任务结束后自动调用 ComfyUI `/free` 释放显存，防止在 L4 24GB 或 A100 40GB 上切换 Krea 2 / MOSS-Image / MiniMax H3 时 OOM。  
   - 若连续批量跑**同一个模型**，可在前几次调用加上 `-KeepVram` 跳过模型卸载（热机出图速度显著提升）；**切换模型前或全部任务结束后**，务必去掉 `-KeepVram` 或手动执行 `-Mode free`。

3. **长视频务必调大 `-TimeoutSec`**  
   - 生成 8 秒 `1280x704` 有声视频在 A100 上通常需要 12~15 分钟，请将 `-TimeoutSec` 设为 `1200` 或更高（默认 `900` 秒）。

4. **Krea 2 提示词避免空泛模板词**  
   - 减少单纯堆砌 `masterpiece, anime, cute` 等泛化标签；直接描述**画材、笔触、色彩限制、光影层次与构图景别**，更能发挥 Krea 2 底座极宽的风格跨度。

5. **按需释放 Colab 运行时**  
   - 全部任务完成后建议执行一次 `-Mode free`，并在 Google Colab 右上角断开并删除运行时，避免持续占用计算单元。

6. **Krea 2 在 A100 / `torch + cu130` 下默认避开 `bf16`**  
   - 在当前 Colab `torch + cu130` 环境下，Krea 2 的 `bf16` 权重容易触发纯彩噪输出；因此 Notebook v3 在 `PRECISION_MODE="auto"`（含 A100）下已默认拉取实测稳定的 `krea2_turbo_int8_convrot.safetensors` + `qwen3vl_4b_fp8_scaled.safetensors`（仅在手动将 `PRECISION_MODE` 设为 `"bf16"` 时才拉取 `bf16`）。客户端 `cloud_studio.ps1` 亦优先匹配 `int8_convrot` / `fp8_scaled`，将 `bf16` 置于兜底最后。

---

## License

本项目采用 [MIT License](./LICENSE) 开源。各模型权重及第三方 ComfyUI 节点仓库请遵循其上游各自许可协议。
