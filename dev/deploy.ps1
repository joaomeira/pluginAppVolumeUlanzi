# Copia o plugin deste repositório para a pasta de plugins do Ulanzi Studio.
# Uso: powershell -ExecutionPolicy Bypass -File dev\deploy.ps1
# Feche/reinicie o Ulanzi Studio depois para carregar a versão nova.

$ErrorActionPreference = 'Stop'
$pkg     = 'br.com.meyrx.ulanzi.appvolume.ulanziPlugin'
$src     = Join-Path (Split-Path -Parent $PSScriptRoot) $pkg
$plugins = Join-Path $env:APPDATA 'Ulanzi\UlanziDeck\Plugins'
$dest    = Join-Path $plugins $pkg

New-Item -ItemType Directory -Force $dest | Out-Null

# /E copia subpastas; não apaga nada no destino (log e node_modules de lá ficam).
robocopy $src $dest /E /XD .git node_modules /XF appvolume-plugin.log /NFL /NDL /NJH /NP
if ($LASTEXITCODE -ge 8) { throw "robocopy falhou (código $LASTEXITCODE)" }

# Sempre: alinha node_modules ao package-lock copiado (atualizações de dependência chegam também)
& {
    Push-Location $dest
    try { npm install --omit=dev --no-audit --no-fund } finally { Pop-Location }
}

Write-Host "Plugin enviado para $dest"
