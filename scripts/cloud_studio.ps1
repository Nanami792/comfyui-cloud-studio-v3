<#
.SYNOPSIS
  ComfyUI Cloud Studio v3 通用远程调用客户端 (Krea 2 / MOSS-Image / MiniMax H3 / RMBG-2.0).
.DESCRIPTION
  基于 PowerShell 7+ 与 curl.exe 调度 Google Colab 云端 ComfyUI 服务。
  内置显存保护机制：默认每次任务结束后自动调用 ComfyUI /free 卸载模型，防止切换大模型时发生显存溢出 (OOM)。
  默认直连网络；如需通过本地代理访问，可通过 -Proxy 参数按需传入。
.EXAMPLE
  # 1) 首次指定隧道地址并查询云端状态（地址会自动缓存到 scripts\last_server.txt，后续命令可省略 -Server）
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Server https://<tunnel-id>.trycloudflare.com -Mode status

  # 2) MOSS-Image 写实人像 / 精准中文排版（可选 -Cutout 自动串联 RMBG-2.0 透明抠图）
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode moss -Width 1024 -Height 1360 -Steps 30 -Cfg 4.5 -Prompt "一位站在雨夜街头的年轻旅人，背景招牌清晰写着「深夜咖啡馆」" -OutFile .\moss_out.png

  # 3) Krea 2 复古二次元插画（支持风格 LoRA 与 -Cutout 抠图）
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode krea2 -Lora retroanime -Width 1024 -Height 1024 -Steps 8 -Prompt "retro anime illustration, warm dusk light, rooftop garden" -OutFile .\krea2_out.png

  # 3b) Krea 2 12步原生1080p 二次元 F4/F1 多 LoRA 配方（默认 1920x1088, 12 steps, CFG 1.0, er_sde + simple）
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode krea2 -Preset anime_f4 -Prompt "anime illustration, stained glass greenhouse, translucent lace, crystal prism bokeh, golden rim light" -OutFile .\krea2_f4.png

  # 4) MiniMax H3-Image 文生图 / 多参考图融合编辑
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode h3-image -RefImages @(".\char.png", ".\bg.png") -Width 1280 -Height 704 -Steps 6 -Prompt "将图一人物自然融入图二雨夜街景光影中" -OutFile .\merged.png

  # 5) MiniMax H3 FL2VA 首尾帧有声视频（宽高须为 32 的倍数；如用 8 秒建议调大 -TimeoutSec）
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode h3-fl2va -FirstFrame .\start.png -LastFrame .\end.png -Width 1280 -Height 704 -Seconds 3 -Steps 8 -Prompt "镜头缓慢推近，微风吹动发丝，轻柔环境音" -OutFile .\fl2va_out.mp4

  # 6) MiniMax H3 Ref2VA 参考图有声视频
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode h3-ref2va -RefImages @(".\ref1.png") -Width 1280 -Height 704 -Seconds 3 -Steps 4 -Prompt "角色转身微笑，配轻快原声音乐" -OutFile .\ref2va_out.mp4

  # 7) RMBG-2.0 单独透明抠图 / 手动释放云端显存
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode rmbg -InputImage .\src.png -OutFile .\src_cutout.png
  pwsh -NoProfile -File .\scripts\cloud_studio.ps1 -Mode free
#>
param(
    [Parameter(Mandatory = $false)]
    [ValidateSet('krea2', 'moss', 'h3-image', 'h3-fl2va', 'h3-ref2va', 'rmbg', 'status', 'free')]
    [string]$Mode = 'status',

    [Parameter(Mandatory = $false)]
    [string]$Server,

    [Parameter(Mandatory = $false)]
    [string]$Prompt = '',

    [Parameter(Mandatory = $false)]
    [string]$NegativePrompt = '',

    [Parameter(Mandatory = $false)]
    [double]$Cfg = 0.0,

    [Parameter(Mandatory = $false)]
    [int]$Width = 0,

    [Parameter(Mandatory = $false)]
    [int]$Height = 0,

    [Parameter(Mandatory = $false)]
    [double]$Seconds = 3.0,

    [Parameter(Mandatory = $false)]
    [int]$Steps = 0,

    [Parameter(Mandatory = $false)]
    [long]$Seed = -1,

    [Parameter(Mandatory = $false)]
    [ValidateSet('', 'retroanime', 'softwatercolor', 'rainywindow', 'style_reference')]
    [string]$Lora = '',

    [Parameter(Mandatory = $false)]
    [double]$LoraStrength = 0.85,

    [Parameter(Mandatory = $false)]
    [ValidateSet('', 'anime_f4', 'anime_f1')]
    [string]$Preset = '',

    [Parameter(Mandatory = $false)]
    [string]$FirstFrame = '',

    [Parameter(Mandatory = $false)]
    [string]$LastFrame = '',

    [Parameter(Mandatory = $false)]
    [string]$InputImage = '',

    [Parameter(Mandatory = $false)]
    [string[]]$RefImages = @(),

    [Parameter(Mandatory = $false)]
    [switch]$Cutout,

    [Parameter(Mandatory = $false)]
    [switch]$KeepVram,

    [Parameter(Mandatory = $false)]
    [string]$OutFile = '',

    [Parameter(Mandatory = $false)]
    [string]$Proxy = '',

    [Parameter(Mandatory = $false)]
    [int]$TimeoutSec = 900
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom

if (-not [string]::IsNullOrWhiteSpace($Preset) -and $Mode -ne 'krea2') {
    throw "-Preset 参数仅支持 -Mode krea2（当前 Mode=$Mode）。"
}

# 读取或缓存最近一次使用的隧道地址
$lastServerFile = Join-Path $PSScriptRoot 'last_server.txt'
if ([string]::IsNullOrWhiteSpace($Server)) {
    if (Test-Path -LiteralPath $lastServerFile) {
        $Server = (Get-Content -LiteralPath $lastServerFile -Raw -Encoding UTF8).Trim()
    } else {
        throw "请首次通过 -Server https://<tunnel-id>.trycloudflare.com 指定 Colab ComfyUI 地址。"
    }
}
$Server = $Server.TrimEnd('/')
[System.IO.File]::WriteAllText($lastServerFile, $Server, $utf8NoBom)

function Invoke-ComfyCurl {
    param(
        [string]$Path,
        [string]$Method = 'GET',
        [string]$JsonFile = '',
        [string]$JsonBody = '',
        [string]$OutPath = '',
        [int]$MaxTime = 30
    )
    $args = @('-sS', '-m', "$MaxTime", '--tlsv1.3')
    if (-not [string]::IsNullOrWhiteSpace($Proxy)) {
        $args += @('-x', $Proxy)
    }
    if ($Method -ne 'GET') {
        $args += @('-X', $Method)
    }
    if (-not [string]::IsNullOrWhiteSpace($JsonFile)) {
        $args += @('-H', 'Content-Type: application/json', '--data-binary', "@$JsonFile")
    } elseif (-not [string]::IsNullOrWhiteSpace($JsonBody)) {
        $args += @('-H', 'Content-Type: application/json', '-d', $JsonBody)
    }
    if (-not [string]::IsNullOrWhiteSpace($OutPath)) {
        $args += @('-o', $OutPath)
    }
    $args += "$Server$Path"
    $lastErr = ''
    # /prompt 非幂等，失败时不自动重试，防止云端队列重复提交
    $attempts = if ($Path -eq '/prompt') { 1 } else { 4 }
    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        $res = & curl.exe @args 2>$null
        if ($LASTEXITCODE -eq 0) {
            return ($res -join "`n")
        }
        if ($Path -eq '/prompt') {
            throw '提交 /prompt 状态不明，请先检查云端队列或执行 -Mode status，避免重复提交。'
        }
        $lastErr = "curl exit=$LASTEXITCODE on $Path (attempt $attempt/$attempts)"
        Start-Sleep -Milliseconds (700 * $attempt)
    }
    throw "curl failed after retries: $lastErr"
}

function Upload-ComfyImage {
    param([string]$LocalPath)
    if (-not (Test-Path -LiteralPath $LocalPath)) {
        throw "找不到本地图片: $LocalPath"
    }
    $args = @('-sS', '-m', '60', '--tlsv1.3')
    if (-not [string]::IsNullOrWhiteSpace($Proxy)) {
        $args += @('-x', $Proxy)
    }
    $args += @('-F', "image=@$LocalPath", '-F', 'overwrite=true', "$Server/upload/image")
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        $raw = (& curl.exe @args 2>$null) -join "`n"
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($raw)) {
            $obj = $raw | ConvertFrom-Json
            if ($obj.name) { return [string]$obj.name }
        }
        Start-Sleep -Milliseconds (700 * $attempt)
    }
    throw "Upload failed after retries: $LocalPath"
}

function Free-ComfyVram {
    Invoke-ComfyCurl -Path '/free' -Method 'POST' -JsonBody '{"unload_models":true,"free_memory":true}' -MaxTime 20 | Out-Null
    Write-Host "🧹 已调用 /free 卸载云端模型并释放显存。"
}

function Get-AvailableModels {
    param([string]$NodeName, [string]$FieldName)
    $raw = Invoke-ComfyCurl -Path "/object_info/$NodeName" -MaxTime 20
    $obj = $raw | ConvertFrom-Json
    $field = $obj.$NodeName.input.required.$FieldName
    if ($field -is [System.Array] -and $field.Count -gt 0) {
        if ($field[0] -eq 'COMBO') {
            if ($field.Count -gt 1 -and $null -ne $field[1] -and $null -ne $field[1].options) {
                return @($field[1].options)
            }
            return @()
        }
        if ($field[0] -is [System.Array]) {
            return @($field[0])
        }
    }
    return @()
}

function Pick-MatchingModel {
    param([string[]]$Available, [string[]]$Patterns, [string]$Label)
    foreach ($pat in $Patterns) {
        $hit = $Available | Where-Object { $_ -like $pat } | Select-Object -First 1
        if ($hit) { return [string]$hit }
    }
    throw "云端未找到匹配的 $Label 模型（当前可用: $($Available -join ', ')）"
}

function Resolve-ExactLora {
    param([string[]]$Available, [string]$FileName)
    $preferred = "custom_style_loras/krea2/$FileName".ToLowerInvariant()
    $prefHits = @()
    $rootHits = @()
    $otherHits = @()
    foreach ($item in $Available) {
        $s = [string]$item
        $norm = $s.Replace('\', '/')
        $normLower = $norm.ToLowerInvariant()
        if ($normLower -eq $preferred) {
            $prefHits += $s
        } elseif ($norm.IndexOf('/') -lt 0 -and $norm -ieq $FileName) {
            $rootHits += $s
        } elseif ([System.IO.Path]::GetFileName($norm) -ieq $FileName) {
            $otherHits += $s
        }
    }
    if ($prefHits.Count -eq 1) { return $prefHits[0] }
    if ($prefHits.Count -gt 1) { throw "在 custom_style_loras/krea2/ 中检测到多个大小写冲突的 LoRA '$FileName'：$($prefHits -join ', ')" }
    if ($rootHits.Count -eq 1) { return $rootHits[0] }
    if ($rootHits.Count -gt 1) { throw "在 loras 根目录检测到多个大小写冲突的 LoRA '$FileName'：$($rootHits -join ', ')" }
    if ($otherHits.Count -eq 1) { return $otherHits[0] }
    if ($otherHits.Count -gt 1) { throw "在其他子目录检测到多个同名 LoRA '$FileName'，请将其规范放入 AI_Models/custom_style_loras/krea2/ 以消除歧义：$($otherHits -join ', ')" }
    return $null
}

function Get-H3FrameLength {
    # MiniMax H3 帧数需满足 frame_count % 17 == 5
    param([double]$Sec)
    $rawFrames = [math]::Max(5, [int][math]::Round($Sec * 24.0))
    $rem = $rawFrames % 17
    $delta = (5 - $rem + 17) % 17
    return ($rawFrames + $delta)
}

if ($Mode -eq 'free') {
    Free-ComfyVram
    $s = (Invoke-ComfyCurl -Path '/system_stats' -MaxTime 15) | ConvertFrom-Json
    $dev = $s.devices[0]
    Write-Host ("VRAM free: {0:F1} GB / {1:F1} GB | RAM free: {2:F1} GB / {3:F1} GB" -f ($dev.vram_free/1GB), ($dev.vram_total/1GB), ($s.system.ram_free/1GB), ($s.system.ram_total/1GB))
    exit 0
}

if ($Mode -eq 'status') {
    $s = (Invoke-ComfyCurl -Path '/system_stats' -MaxTime 15) | ConvertFrom-Json
    $dev = $s.devices[0]
    Write-Host "=== Cloud ComfyUI Status ($Server) ==="
    Write-Host ("GPU: {0} | VRAM: {1:F1}/{2:F1} GB | RAM: {3:F1}/{4:F1} GB" -f $dev.name, ($dev.vram_free/1GB), ($dev.vram_total/1GB), ($s.system.ram_free/1GB), ($s.system.ram_total/1GB))
    Write-Host ("ComfyUI: {0} | PyTorch: {1}" -f $s.system.comfyui_version, $s.system.pytorch_version)
    Write-Host ("UNETs: " + ((Get-AvailableModels 'UNETLoader' 'unet_name') -join ', '))
    Write-Host ("CLIPs: " + ((Get-AvailableModels 'CLIPLoader' 'clip_name') -join ', '))
    Write-Host ("VAEs:  " + ((Get-AvailableModels 'VAELoader' 'vae_name') -join ', '))
    Write-Host ("LoRAs: " + ((Get-AvailableModels 'LoraLoaderModelOnly' 'lora_name') -join ', '))
    exit 0
}

if ($Mode -ne 'rmbg' -and [string]::IsNullOrWhiteSpace($Prompt)) {
    throw "请通过 -Prompt 传入提示词。"
}
if ($Mode -eq 'rmbg' -and [string]::IsNullOrWhiteSpace($InputImage)) {
    throw "rmbg 模式请通过 -InputImage 传入待抠图的本地图片路径。"
}
if ($Mode -eq 'h3-ref2va' -and $RefImages.Count -eq 0) {
    throw "h3-ref2va 模式请通过 -RefImages 传入至少一张参考图路径。"
}
if ($Seed -lt 0) {
    $Seed = Get-Random -Minimum 100000 -Maximum 999999999
}

$unets = Get-AvailableModels 'UNETLoader' 'unet_name'
$clips = Get-AvailableModels 'CLIPLoader' 'clip_name'
$vaes  = Get-AvailableModels 'VAELoader' 'vae_name'
$loras = Get-AvailableModels 'LoraLoaderModelOnly' 'lora_name'

$graph = @{}
$saveNodeId = ''
$isVideo = $false

if ($Mode -eq 'krea2') {
    if (-not [string]::IsNullOrWhiteSpace($Preset) -and -not [string]::IsNullOrWhiteSpace($Lora)) {
        throw "Krea 2 -Preset ($Preset) 与 -Lora ($Lora) 请勿同时指定。"
    }
    $isAnimePreset = $Preset -in @('anime_f4', 'anime_f1')
    if ($isAnimePreset) {
        if ($Width -le 0) { $Width = 1920 }
        if ($Height -le 0) { $Height = 1088 }
        if ($Steps -le 0) { $Steps = 12 }
        $kreaCfg = if ($Cfg -gt 0) { $Cfg } else { 1.0 }
        $kreaSampler = 'er_sde'
        $kreaScheduler = 'simple'
        $availSamplers = Get-AvailableModels 'KSampler' 'sampler_name'
        if ($availSamplers.Count -eq 0) {
            Write-Warning "无法从云端 /object_info/KSampler 解析可用 sampler_name 列表，跳过 '$kreaSampler' 预检。"
        } elseif ($availSamplers -cnotcontains $kreaSampler) {
            throw "云端 ComfyUI 的 KSampler 不支持采样器 '$kreaSampler'（请更新 ComfyUI；当前可用: $($availSamplers -join ', ')）。"
        }
        $availSchedulers = Get-AvailableModels 'KSampler' 'scheduler'
        if ($availSchedulers.Count -eq 0) {
            Write-Warning "无法从云端 /object_info/KSampler 解析可用 scheduler 列表，跳过 '$kreaScheduler' 预检。"
        } elseif ($availSchedulers -cnotcontains $kreaScheduler) {
            throw "云端 ComfyUI 的 KSampler 不支持调度器 '$kreaScheduler'（请更新 ComfyUI；当前可用: $($availSchedulers -join ', ')）。"
        }
    } else {
        if ($Width -le 0) { $Width = 1024 }
        if ($Height -le 0) { $Height = 1024 }
        if ($Steps -le 0) { $Steps = 8 }
        $kreaCfg = 1.0
        $kreaSampler = 'euler'
        $kreaScheduler = 'simple'
    }
    $unet = Pick-MatchingModel $unets @('krea2_turbo_int8_convrot*', 'krea2_turbo_fp8_scaled*', 'krea2_turbo_int8*', 'krea2_turbo_fp8*', 'krea2_turbo_bf16*') 'Krea 2 Turbo'
    $clip = Pick-MatchingModel $clips @('qwen3vl_4b_fp8_scaled*', 'qwen3vl_4b_fp8*', 'qwen3vl_4b_int8*', 'qwen3vl_4b_bf16*', 'qwen3vl_4b_*') 'Krea 2 CLIP'
    $vae  = Pick-MatchingModel $vaes  @('qwen_image_vae*') 'Krea 2 VAE'

    $graph["1"] = @{ class_type = "UNETLoader"; inputs = @{ unet_name = $unet; weight_dtype = "default" } }
    $modelRef = @("1", 0)
    if ($isAnimePreset) {
        $recipe = if ($Preset -eq 'anime_f4') {
            @(
                @{ File = 'Krea2_Lumen.safetensors'; Strength = 0.70 },
                @{ File = 'tekito_midori_k2_c1-st6000.safetensors'; Strength = 0.42 },
                @{ File = 'z3zz4-k2-5_c1-st6000.safetensors'; Strength = 0.38 },
                @{ File = 'coria_krea2.safetensors'; Strength = 0.28 },
                @{ File = 'Yoneyama_Mai_Krea2.safetensors'; Strength = 0.22 },
                @{ File = 'Krea2_AnimeColor_NeonCrystalArt.safetensors'; Strength = 0.22 }
            )
        } else {
            @(
                @{ File = 'Krea2_Lumen.safetensors'; Strength = 0.75 },
                @{ File = 'tekito_midori_k2_c1-st6000.safetensors'; Strength = 0.40 },
                @{ File = 'z3zz4-k2-5_c1-st6000.safetensors'; Strength = 0.35 },
                @{ File = 'Krea2_AnimeColor_NeonCrystalArt.safetensors'; Strength = 0.28 }
            )
        }
        $resolvedChain = @()
        $missingFiles = @()
        foreach ($item in $recipe) {
            $hit = Resolve-ExactLora -Available $loras -FileName $item.File
            if ($hit) {
                $resolvedChain += @{ Name = $hit; Strength = $item.Strength }
            } else {
                $missingFiles += $item.File
            }
        }
        if ($missingFiles.Count -gt 0) {
            throw ("Krea 2 预设 '$Preset' 缺少以下 LoRA 文件（共缺 {0} 个）：{1}。请将它们放入 Google Drive 的 AI_Models/custom_style_loras/krea2/ 目录（或 ComfyUI/models/loras/）后重启/刷新 ComfyUI。" -f $missingFiles.Count, ($missingFiles -join ', '))
        }
        $loraNodeBase = 20
        for ($i = 0; $i -lt $resolvedChain.Count; $i++) {
            $nid = [string]($loraNodeBase + $i)
            $graph[$nid] = @{
                class_type = "LoraLoaderModelOnly"
                inputs     = @{
                    model          = $modelRef
                    lora_name      = $resolvedChain[$i].Name
                    strength_model = [double]$resolvedChain[$i].Strength
                }
            }
            $modelRef = @($nid, 0)
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($Lora)) {
        $loraFile = Pick-MatchingModel $loras @("krea2_$Lora*") "Krea 2 LoRA ($Lora)"
        $graph["2"] = @{ class_type = "LoraLoaderModelOnly"; inputs = @{ model = @("1", 0); lora_name = $loraFile; strength_model = $LoraStrength } }
        $modelRef = @("2", 0)
    }
    $graph["3"] = @{ class_type = "CLIPLoader"; inputs = @{ clip_name = $clip; type = "krea2"; device = "default" } }
    $graph["4"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $vae } }

    if ($Lora -eq 'style_reference') {
        $styleRefs = @($RefImages | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($styleRefs.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($InputImage)) {
            $styleRefs = @($InputImage)
        }
        if ($styleRefs.Count -eq 0) {
            throw "Krea 2 style_reference 模式必须通过 -RefImages（或 -InputImage）传入 1~3 张风格参考图，不传参考图直接干跑会导致输出异常/彩噪。"
        }
        if ($styleRefs.Count -gt 3) {
            Write-Warning "Krea 2 style_reference 最多支持 3 张参考图，已自动截取前 3 张。"
            $styleRefs = $styleRefs[0..2]
        }
        $graph["11"] = @{ class_type = "ModelSamplingFlux"; inputs = @{ model = $modelRef; max_shift = 1.15; base_shift = 0.5; width = $Width; height = $Height } }
        $editInputs = @{ clip = @("3", 0); vae = @("4", 0); prompt = $Prompt }
        for ($i = 0; $i -lt $styleRefs.Count; $i++) {
            $upName = Upload-ComfyImage $styleRefs[$i]
            $imgNodeId = "4$i"
            $graph[$imgNodeId] = @{ class_type = "LoadImage"; inputs = @{ image = $upName } }
            $editInputs["image$($i + 1)"] = @($imgNodeId, 0)
        }
        $graph["5"]  = @{ class_type = "TextEncodeQwenImageEditPlus"; inputs = $editInputs }
        $graph["51"] = @{ class_type = "FluxKontextMultiReferenceLatentMethod"; inputs = @{ conditioning = @("5", 0); reference_latents_method = "index_timestep_zero" } }
        $graph["6"]  = @{ class_type = "ConditioningZeroOut"; inputs = @{ conditioning = @("51", 0) } }
        $graph["7"]  = @{ class_type = "EmptyLatentImage"; inputs = @{ width = $Width; height = $Height; batch_size = 1 } }
        $graph["81"] = @{ class_type = "CFGGuider"; inputs = @{ model = @("11", 0); positive = @("51", 0); negative = @("6", 0); cfg = $kreaCfg } }
        $graph["82"] = @{ class_type = "BasicScheduler"; inputs = @{ model = @("11", 0); scheduler = $kreaScheduler; steps = $Steps; denoise = 1.0 } }
        $graph["83"] = @{ class_type = "KSamplerSelect"; inputs = @{ sampler_name = $kreaSampler } }
        $graph["84"] = @{ class_type = "RandomNoise"; inputs = @{ noise_seed = $Seed } }
        $graph["8"]  = @{ class_type = "SamplerCustomAdvanced"; inputs = @{ noise = @("84", 0); guider = @("81", 0); sampler = @("83", 0); sigmas = @("82", 0); latent_image = @("7", 0) } }
        $graph["9"]  = @{ class_type = "VAEDecode"; inputs = @{ samples = @("8", 0); vae = @("4", 0) } }
    } else {
        $graph["5"] = @{ class_type = "CLIPTextEncode"; inputs = @{ clip = @("3", 0); text = $Prompt } }
        $graph["6"] = @{ class_type = "ConditioningZeroOut"; inputs = @{ conditioning = @("5", 0) } }
        $graph["7"] = @{ class_type = "EmptyLatentImage"; inputs = @{ width = $Width; height = $Height; batch_size = 1 } }
        $graph["8"] = @{ class_type = "KSampler"; inputs = @{ model = $modelRef; positive = @("5", 0); negative = @("6", 0); latent_image = @("7", 0); seed = $Seed; steps = $Steps; cfg = $kreaCfg; sampler_name = $kreaSampler; scheduler = $kreaScheduler; denoise = 1 } }
        $graph["9"] = @{ class_type = "VAEDecode"; inputs = @{ samples = @("8", 0); vae = @("4", 0) } }
    }
    $imgOutRef = @("9", 0)
    if ($Cutout) {
        $graph["95"] = @{ class_type = "RMBG"; inputs = @{ image = @("9", 0); model = "RMBG-2.0"; sensitivity = 1.0; process_res = 1024; mask_blur = 0; mask_offset = 0; invert_output = $false; background = "Alpha" } }
        $imgOutRef = @("95", 0)
    }
    $kreaPrefix = if ($isAnimePreset) { "CloudStudio_Krea2_$Preset" } else { "CloudStudio_Krea2" }
    $graph["10"] = @{ class_type = "SaveImage"; inputs = @{ images = $imgOutRef; filename_prefix = $kreaPrefix } }
    $saveNodeId = "10"
}
elseif ($Mode -eq 'moss') {
    if ($Width -le 0) { $Width = 1024 }
    if ($Height -le 0) { $Height = 1360 }
    if ($Steps -le 0) { $Steps = 30 }
    if ($Cfg -le 0) { $Cfg = 4.5 }
    if ([string]::IsNullOrWhiteSpace($NegativePrompt)) {
        $NegativePrompt = "模糊, 3D渲染, 塑料感, 磨皮, 变形文字, 乱码, 多余肢体, 多余的手, 三条腿, 多余的腿, 六指, 手部畸形, 比例错误, 断肢, 身体错位"
    }
    $unet = Pick-MatchingModel $unets @('moss_image_sft_bf16*', 'moss_image_sft_int8*', 'moss_image_*') 'MOSS-Image'
    $clip = Pick-MatchingModel $clips @('qwen3.5_9b_bf16*', 'qwen3.5_9b_w4a8*', 'qwen3.5_9b_*') 'MOSS Qwen3.5-9B CLIP'
    $vae  = Pick-MatchingModel $vaes  @('flux2-vae_small*', 'flux2-vae*') 'MOSS Flux2 VAE'

    $graph["1"] = @{ class_type = "UNETLoader"; inputs = @{ unet_name = $unet; weight_dtype = "default" } }
    $graph["2"] = @{ class_type = "CLIPLoader"; inputs = @{ clip_name = $clip; type = "moss_image"; device = "default" } }
    $graph["3"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $vae } }
    $graph["4"] = @{ class_type = "CLIPTextEncode"; inputs = @{ clip = @("2", 0); text = $Prompt } }
    $graph["5"] = @{ class_type = "CLIPTextEncode"; inputs = @{ clip = @("2", 0); text = $NegativePrompt } }
    $graph["6"] = @{ class_type = "EmptySD3LatentImage"; inputs = @{ width = $Width; height = $Height; batch_size = 1 } }
    $graph["7"] = @{ class_type = "KSampler"; inputs = @{ model = @("1", 0); positive = @("4", 0); negative = @("5", 0); latent_image = @("6", 0); seed = $Seed; steps = $Steps; cfg = $Cfg; sampler_name = "euler"; scheduler = "simple"; denoise = 1.0 } }
    $graph["8"] = @{ class_type = "VAEDecode"; inputs = @{ samples = @("7", 0); vae = @("3", 0) } }
    $imgOutRef = @("8", 0)
    if ($Cutout) {
        $graph["95"] = @{ class_type = "RMBG"; inputs = @{ image = @("8", 0); model = "RMBG-2.0"; sensitivity = 1.0; process_res = 1024; mask_blur = 0; mask_offset = 0; invert_output = $false; background = "Alpha" } }
        $imgOutRef = @("95", 0)
    }
    $graph["10"] = @{ class_type = "SaveImage"; inputs = @{ images = $imgOutRef; filename_prefix = "CloudStudio_MOSS" } }
    $saveNodeId = "10"
}
elseif ($Mode -eq 'h3-image') {
    if ($Width -le 0) { $Width = 1024 }
    if ($Height -le 0) { $Height = 1024 }
    if ($Steps -le 0) { $Steps = 6 }
    $unet = Pick-MatchingModel $unets @('minimax_h3_image_pruned_bf16*', 'minimax_h3_image_pruned_int8*', 'minimax_h3_image_*') 'MiniMax H3-Image'
    $clip = Pick-MatchingModel $clips @('qwen3vl_32b_minimax_h3_*') 'MiniMax H3 32B CLIP'
    $vae  = Pick-MatchingModel $vaes  @('minimax_h3_image_vae_*') 'MiniMax H3-Image VAE'

    $graph["1"] = @{ class_type = "UNETLoader"; inputs = @{ unet_name = $unet; weight_dtype = "default" } }
    $graph["2"] = @{ class_type = "CLIPLoader"; inputs = @{ clip_name = $clip; type = "minimax"; device = "default" } }
    $graph["3"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $vae } }
    $condInputs = @{ clip = @("2", 0); vae = @("3", 0); prompt = $Prompt; width = $Width; height = $Height }
    if ($RefImages.Count -gt 0) {
        $idx = 0
        foreach ($rf in $RefImages) {
            $upName = Upload-ComfyImage $rf
            $nodeKey = "4$idx"
            $graph[$nodeKey] = @{ class_type = "LoadImage"; inputs = @{ image = $upName } }
            $condInputs["images.image_$idx"] = @($nodeKey, 0)
            $idx++
        }
    }
    $graph["5"] = @{ class_type = "MiniMaxH3ImageConditioning"; inputs = $condInputs }
    $graph["6"] = @{ class_type = "ConditioningZeroOut"; inputs = @{ conditioning = @("5", 0) } }
    $graph["7"] = @{ class_type = "KSampler"; inputs = @{ model = @("1", 0); positive = @("5", 0); negative = @("6", 0); latent_image = @("5", 1); seed = $Seed; steps = $Steps; cfg = 1; sampler_name = "euler"; scheduler = "simple"; denoise = 1 } }
    $graph["8"] = @{ class_type = "VAEDecode"; inputs = @{ samples = @("7", 0); vae = @("3", 0) } }
    $imgOutRef = @("8", 0)
    if ($Cutout) {
        $graph["95"] = @{ class_type = "RMBG"; inputs = @{ image = @("8", 0); model = "RMBG-2.0"; sensitivity = 1.0; process_res = 1024; mask_blur = 0; mask_offset = 0; invert_output = $false; background = "Alpha" } }
        $imgOutRef = @("95", 0)
    }
    $graph["10"] = @{ class_type = "SaveImage"; inputs = @{ images = $imgOutRef; filename_prefix = "CloudStudio_H3Image" } }
    $saveNodeId = "10"
}
elseif ($Mode -eq 'rmbg') {
    $upName = Upload-ComfyImage $InputImage
    $graph["1"] = @{ class_type = "LoadImage"; inputs = @{ image = $upName } }
    $graph["2"] = @{ class_type = "RMBG"; inputs = @{ image = @("1", 0); model = "RMBG-2.0"; sensitivity = 1.0; process_res = 1024; mask_blur = 0; mask_offset = 0; invert_output = $false; background = "Alpha" } }
    $graph["3"] = @{ class_type = "SaveImage"; inputs = @{ images = @("2", 0); filename_prefix = "CloudStudio_RMBG" } }
    $saveNodeId = "3"
}
elseif ($Mode -eq 'h3-fl2va' -or $Mode -eq 'h3-ref2va') {
    $isVideo = $true
    if ($Width -le 0) { $Width = 768 }
    if ($Height -le 0) { $Height = 768 }
    if (($Width % 32 -ne 0) -or ($Height % 32 -ne 0)) {
        throw "MiniMax H3 视频宽高 (${Width}x${Height}) 必须是 32 的整数倍（例如 1280x704、1024x576、768x768、704x1280）。"
    }
    $frames = Get-H3FrameLength $Seconds
    $clip = Pick-MatchingModel $clips @('qwen3vl_32b_minimax_h3_*') 'MiniMax H3 32B CLIP'
    $vvae = Pick-MatchingModel $vaes  @('minimax_h3_video_vae_*') 'MiniMax H3 Video VAE'
    $avae = Pick-MatchingModel $vaes  @('minimax_h3_audio_vae_*') 'MiniMax H3 Audio VAE'

    if ($Mode -eq 'h3-fl2va') {
        if ($Steps -le 0) { $Steps = 8 }
        $unet = Pick-MatchingModel $unets @('minimax_h3_fl2va_pruned_bf16*', 'minimax_h3_fl2va_pruned_int8*', 'minimax_h3_fl2va_*') 'MiniMax H3 FL2VA'
        $loraPat = if ($Steps -le 4) { @('minimax_h3_fl2v_turbo_4step*', 'minimax_h3_fl2v_turbo_8step*') } else { @('minimax_h3_fl2v_turbo_8step*', 'minimax_h3_fl2v_turbo_4step*') }
        $loraFile = Pick-MatchingModel $loras $loraPat 'MiniMax H3 FL2V Turbo LoRA'
        $graph["1"] = @{ class_type = "UNETLoader"; inputs = @{ unet_name = $unet; weight_dtype = "default" } }
        $graph["2"] = @{ class_type = "LoraLoaderModelOnly"; inputs = @{ model = @("1", 0); lora_name = $loraFile; strength_model = 1.0 } }
        $graph["3"] = @{ class_type = "CLIPLoader"; inputs = @{ clip_name = $clip; type = "minimax"; device = "default" } }
        $graph["4"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $vvae } }
        $graph["5"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $avae } }
        $vInputs = @{ clip = @("3", 0); vae = @("4", 0); prompt = $Prompt; width = $Width; height = $Height; length = $frames }
        if (-not [string]::IsNullOrWhiteSpace($FirstFrame)) {
            $ffName = Upload-ComfyImage $FirstFrame
            $graph["6"] = @{ class_type = "LoadImage"; inputs = @{ image = $ffName } }
            $vInputs["first_frame"] = @("6", 0)
        }
        if (-not [string]::IsNullOrWhiteSpace($LastFrame)) {
            $lfName = Upload-ComfyImage $LastFrame
            $graph["61"] = @{ class_type = "LoadImage"; inputs = @{ image = $lfName } }
            $vInputs["last_frame"] = @("61", 0)
        }
        $graph["7"] = @{ class_type = "MiniMaxH3ImageToVideo"; inputs = $vInputs }
    } else {
        if ($Steps -le 0) { $Steps = 4 }
        $unet = Pick-MatchingModel $unets @('minimax_h3_ref2va_pruned_bf16*', 'minimax_h3_ref2va_pruned_int8*', 'minimax_h3_ref2va_*') 'MiniMax H3 Ref2VA'
        $loraFile = Pick-MatchingModel $loras @('minimax_h3_ref2v_turbo_4step*') 'MiniMax H3 Ref2V Turbo LoRA'
        $graph["1"] = @{ class_type = "UNETLoader"; inputs = @{ unet_name = $unet; weight_dtype = "default" } }
        $graph["2"] = @{ class_type = "LoraLoaderModelOnly"; inputs = @{ model = @("1", 0); lora_name = $loraFile; strength_model = 1.0 } }
        $graph["3"] = @{ class_type = "CLIPLoader"; inputs = @{ clip_name = $clip; type = "minimax"; device = "default" } }
        $graph["4"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $vvae } }
        $graph["5"] = @{ class_type = "VAELoader"; inputs = @{ vae_name = $avae } }
        $rInputs = @{ clip = @("3", 0); vae = @("4", 0); audio_vae = @("5", 0); prompt = $Prompt; width = $Width; height = $Height; length = $frames; ref_image_size = "match" }
        $idx = 0
        foreach ($rf in $RefImages) {
            $upName = Upload-ComfyImage $rf
            $nk = "6$idx"
            $graph[$nk] = @{ class_type = "LoadImage"; inputs = @{ image = $upName } }
            $rInputs["ref_images.image_$idx"] = @($nk, 0)
            $idx++
        }
        $graph["7"] = @{ class_type = "MiniMaxH3ReferenceToVideo"; inputs = $rInputs }
    }

    $graph["8"]  = @{ class_type = "BasicGuider"; inputs = @{ model = @("2", 0); conditioning = @("7", 0) } }
    $graph["9"]  = @{ class_type = "BasicScheduler"; inputs = @{ model = @("2", 0); scheduler = "simple"; steps = $Steps; denoise = 1.0 } }
    $graph["10"] = @{ class_type = "KSamplerSelect"; inputs = @{ sampler_name = "res_multistep" } }
    $graph["11"] = @{ class_type = "RandomNoise"; inputs = @{ noise_seed = $Seed } }
    $graph["12"] = @{ class_type = "SamplerCustomAdvanced"; inputs = @{ noise = @("11", 0); guider = @("8", 0); sampler = @("10", 0); sigmas = @("9", 0); latent_image = @("7", 1) } }
    $graph["13"] = @{ class_type = "VAEDecode"; inputs = @{ samples = @("12", 0); vae = @("4", 0) } }
    $graph["14"] = @{ class_type = "VAEDecodeAudio"; inputs = @{ samples = @("12", 0); vae = @("5", 0) } }
    $graph["15"] = @{ class_type = "CreateVideo"; inputs = @{ images = @("13", 0); audio = @("14", 0); fps = 24.0 } }
    $graph["16"] = @{ class_type = "SaveVideo"; inputs = @{ video = @("15", 0); filename_prefix = "CloudStudio_$Mode"; format = "auto"; codec = "auto" } }
    $saveNodeId = "16"
}

if ([string]::IsNullOrWhiteSpace($OutFile)) {
    $ext = if ($isVideo) { 'mp4' } else { 'png' }
    $OutFile = Join-Path (Get-Location).Path ("out_{0}_{1}.{2}" -f $Mode, (Get-Date -Format 'yyyyMMdd_HHmmss'), $ext)
}

$tmpJson = Join-Path ([System.IO.Path]::GetTempPath()) ("comfy_prompt_" + [guid]::NewGuid().ToString('N') + '.json')
[System.IO.File]::WriteAllText($tmpJson, (@{ prompt = $graph } | ConvertTo-Json -Depth 12), $utf8NoBom)

$sw = [System.Diagnostics.Stopwatch]::StartNew()
try {
    $submitRaw = Invoke-ComfyCurl -Path '/prompt' -Method 'POST' -JsonFile $tmpJson -MaxTime 30
    $pidObj = $submitRaw | ConvertFrom-Json
    $promptId = $pidObj.prompt_id
    if (-not $promptId) { throw "提交失败: $submitRaw" }
    Write-Host "🚀 [$Mode] 已提交至云端 (prompt_id=$promptId | seed=$Seed | ${Width}x${Height} | steps=$Steps)"

    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $fileInfo = $null
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 4
        $histRaw = Invoke-ComfyCurl -Path "/history/$promptId" -MaxTime 20
        if ($histRaw -and $histRaw -ne '{}') {
            $hist = $histRaw | ConvertFrom-Json
            $entry = $hist.$promptId
            if ($entry -and ($entry.status.completed -or $entry.status.status_str -eq 'error')) {
                if ($entry.status.status_str -ne 'success') {
                    throw "云端执行失败: $($entry.status | ConvertTo-Json -Depth 8 -Compress)"
                }
                $outBlock = $entry.outputs.$saveNodeId
                if ($outBlock.images) { $fileInfo = $outBlock.images[0] }
                elseif ($outBlock.videos) { $fileInfo = $outBlock.videos[0] }
                break
            }
        }
    }
    if (-not $fileInfo) { throw "等待云端任务超时 ($TimeoutSec 秒)" }

    $outDir = Split-Path -Parent $OutFile
    if (-not [string]::IsNullOrWhiteSpace($outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
    $viewPath = "/view?filename=$([uri]::EscapeDataString($fileInfo.filename))&subfolder=$([uri]::EscapeDataString($fileInfo.subfolder))&type=$([uri]::EscapeDataString($fileInfo.type))"
    Invoke-ComfyCurl -Path $viewPath -OutPath $OutFile -MaxTime 120 | Out-Null
    $it = Get-Item -LiteralPath $OutFile
    $label = if ($isVideo) { '视频生成完成' } else { '图片生成完成' }
    Write-Host ("✅ $label ({0:F1}s) -> {1} ({2:N0} bytes)" -f $sw.Elapsed.TotalSeconds, $it.FullName, $it.Length)
} finally {
    Remove-Item -LiteralPath $tmpJson -Force -ErrorAction SilentlyContinue
    if (-not $KeepVram) {
        try { Free-ComfyVram } catch { Write-Warning "自动 /free 失败: $_" }
    }
}
