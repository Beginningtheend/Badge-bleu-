# ShadowTP - Commun.psm1
# Fonctions utilitaires partagees : journal, normalisation du texte, fichiers, JSON.
# Compatible Windows PowerShell 5.1 et PowerShell 7.

$script:JournalChemin = $null
$script:JournalNiveauConsole = 'INFO'
$script:Silencieux = $false

function Initialize-Journal {
    param([Parameter(Mandatory)][string]$Chemin, [switch]$Silencieux, [string]$NiveauConsole = 'INFO')
    $dossier = Split-Path -Parent $Chemin
    if ($dossier -and -not (Test-Path -LiteralPath $dossier)) { New-Item -ItemType Directory -Path $dossier -Force | Out-Null }
    $script:JournalChemin = $Chemin
    $script:Silencieux = [bool]$Silencieux
    $script:JournalNiveauConsole = $NiveauConsole
    $entete = "# Journal ShadowTP - " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    [System.IO.File]::WriteAllText($Chemin, $entete + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($true)))
}

function Write-Journal {
    param(
        [ValidateSet('DEBUG', 'INFO', 'OK', 'WARN', 'ERREUR', 'ETAPE')][string]$Niveau = 'INFO',
        [Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Message
    )
    $ligne = (Get-Date -Format 'HH:mm:ss') + ' [' + $Niveau + '] ' + $Message
    if ($script:JournalChemin) {
        try { [System.IO.File]::AppendAllText($script:JournalChemin, $ligne + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($false))) } catch { }
    }
    if ($script:Silencieux) { return }
    if ($Niveau -eq 'DEBUG' -and $script:JournalNiveauConsole -ne 'DEBUG') { return }
    $couleur = 'Gray'
    switch ($Niveau) {
        'OK' { $couleur = 'Green' }
        'WARN' { $couleur = 'Yellow' }
        'ERREUR' { $couleur = 'Red' }
        'ETAPE' { $couleur = 'Cyan' }
        'DEBUG' { $couleur = 'DarkGray' }
    }
    if ($Niveau -eq 'ETAPE') { Write-Host ''; Write-Host ('== ' + $Message) -ForegroundColor $couleur }
    else { Write-Host ('  [' + $Niveau + '] ' + $Message) -ForegroundColor $couleur }
}

# --------------------------------------------------------------------------
# Texte
# --------------------------------------------------------------------------

function ConvertTo-TexteNormalise {
    # Minuscules, sans accents, apostrophes et espaces unifies. Sert aux comparaisons.
    param([AllowNull()][AllowEmptyString()][string]$Texte)
    if ($null -eq $Texte) { return '' }
    $t = $Texte
    $t = $t.Replace([string][char]0x2019, "'").Replace([string][char]0x2018, "'").Replace([string][char]0x00B4, "'").Replace([string][char]0x02BC, "'")
    $t = $t.Replace([string][char]0x00A0, ' ').Replace([string][char]0x202F, ' ').Replace([string][char]0x2009, ' ').Replace([string][char]0x200B, '')
    $t = $t.Replace([string][char]0x0153, 'oe').Replace([string][char]0x0152, 'OE').Replace([string][char]0x00E6, 'ae')
    $t = $t.Replace([string][char]0x2026, '...').Replace([string][char]0x2013, '-').Replace([string][char]0x2014, '-')
    $t = $t.Replace([string][char]0x00AB, '"').Replace([string][char]0x00BB, '"').Replace([string][char]0x201C, '"').Replace([string][char]0x201D, '"')
    $f = $t.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $f.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
    }
    $r = $sb.ToString().ToLowerInvariant()
    $r = [regex]::Replace($r, '\s+', ' ')
    return $r.Trim()
}

function ConvertTo-TexteTypo {
    # Unifie la typographie (apostrophes, espaces) sans toucher aux accents ni a la casse.
    param([AllowNull()][AllowEmptyString()][string]$Texte)
    if ($null -eq $Texte) { return '' }
    $t = $Texte.Replace([string][char]0x2019, "'").Replace([string][char]0x2018, "'")
    $t = $t.Replace([string][char]0x00A0, ' ').Replace([string][char]0x202F, ' ').Replace([string][char]0x2009, ' ').Replace([string][char]0x200B, '')
    return [regex]::Replace($t, '[ \t]+', ' ').Trim()
}

function Get-Slug {
    param([string]$Texte)
    $n = ConvertTo-TexteNormalise $Texte
    $n = [regex]::Replace($n, '[^a-z0-9]+', '-').Trim('-')
    return $n
}

function ConvertFrom-HtmlEntites {
    param([AllowNull()][AllowEmptyString()][string]$Texte)
    if ([string]::IsNullOrEmpty($Texte)) { return '' }
    if ($Texte.IndexOf('&') -lt 0) { return $Texte }
    return [System.Net.WebUtility]::HtmlDecode($Texte)
}

function ConvertTo-HtmlEchappe {
    param([AllowNull()][AllowEmptyString()][string]$Texte, [switch]$Attribut)
    if ([string]::IsNullOrEmpty($Texte)) { return '' }
    $t = $Texte.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
    if ($Attribut) { $t = $t.Replace('"', '&quot;') }
    return $t
}

# --------------------------------------------------------------------------
# Fichiers
# --------------------------------------------------------------------------

function Read-TexteFichier {
    # Lit un fichier texte en detectant l'encodage (UTF-8 avec ou sans BOM, sinon Windows-1252).
    param([Parameter(Mandatory)][string]$Chemin)
    $octets = [System.IO.File]::ReadAllBytes($Chemin)
    $bom = $false
    $texte = $null
    $encodage = 'utf-8'
    if ($octets.Length -ge 3 -and $octets[0] -eq 0xEF -and $octets[1] -eq 0xBB -and $octets[2] -eq 0xBF) {
        $bom = $true
        $texte = (New-Object System.Text.UTF8Encoding($false)).GetString($octets, 3, $octets.Length - 3)
    }
    elseif ($octets.Length -ge 2 -and $octets[0] -eq 0xFF -and $octets[1] -eq 0xFE) {
        $encodage = 'utf-16'
        $texte = [System.Text.Encoding]::Unicode.GetString($octets, 2, $octets.Length - 2)
    }
    else {
        try {
            $strict = New-Object System.Text.UTF8Encoding($false, $true)
            $texte = $strict.GetString($octets)
        }
        catch {
            $encodage = 'windows-1252'
            $texte = [System.Text.Encoding]::GetEncoding(1252).GetString($octets)
        }
    }
    return @{ Texte = $texte; Encodage = $encodage; BOM = $bom }
}

function Write-TexteFichier {
    param([Parameter(Mandatory)][string]$Chemin, [Parameter(Mandatory)][AllowEmptyString()][string]$Texte, [switch]$BOM)
    $dossier = Split-Path -Parent $Chemin
    if ($dossier -and -not (Test-Path -LiteralPath $dossier)) { New-Item -ItemType Directory -Path $dossier -Force | Out-Null }
    $enc = New-Object System.Text.UTF8Encoding([bool]$BOM)
    [System.IO.File]::WriteAllText($Chemin, $Texte, $enc)
}

function Copy-DossierSur {
    # Copie recursive d'un dossier. Refuse d'ecraser une destination non vide.
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Destination)
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { throw "Dossier source introuvable : $Source" }
    if (Test-Path -LiteralPath $Destination) {
        $contenu = @(Get-ChildItem -LiteralPath $Destination -Force -ErrorAction SilentlyContinue)
        if ($contenu.Count -gt 0) { throw "La destination existe deja et n'est pas vide : $Destination" }
    }
    else { New-Item -ItemType Directory -Path $Destination -Force | Out-Null }
    $srcFull = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd('\', '/')
    foreach ($f in @(Get-ChildItem -LiteralPath $srcFull -Recurse -Force)) {
        $rel = $f.FullName.Substring($srcFull.Length).TrimStart('\', '/')
        $cible = Join-Path $Destination $rel
        if ($f.PSIsContainer) {
            if (-not (Test-Path -LiteralPath $cible)) { New-Item -ItemType Directory -Path $cible -Force | Out-Null }
        }
        else {
            $d = Split-Path -Parent $cible
            if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            Copy-Item -LiteralPath $f.FullName -Destination $cible -Force
        }
    }
}

function Get-CheminRelatif {
    # Chemin relatif (separateur /) depuis le dossier du fichier $De vers le fichier $Vers.
    param([Parameter(Mandatory)][string]$De, [Parameter(Mandatory)][string]$Vers)
    $a = [System.IO.Path]::GetFullPath((Split-Path -Parent $De)).Replace('\', '/').TrimEnd('/') + '/'
    $b = [System.IO.Path]::GetFullPath($Vers).Replace('\', '/')
    $pa = $a.Split('/')
    $pb = $b.Split('/')
    $i = 0
    $comparaison = [System.StringComparison]::OrdinalIgnoreCase
    while ($i -lt ($pa.Length - 1) -and $i -lt $pb.Length -and [string]::Equals($pa[$i], $pb[$i], $comparaison)) { $i++ }
    $parts = New-Object System.Collections.Generic.List[string]
    for ($j = $i; $j -lt ($pa.Length - 1); $j++) { if ($pa[$j] -ne '') { $parts.Add('..') } }
    for ($j = $i; $j -lt $pb.Length; $j++) { $parts.Add($pb[$j]) }
    return ($parts -join '/')
}

function Get-CheminRelatifProjet {
    # Chemin d'un fichier relatif a la racine du projet, avec des /.
    param([Parameter(Mandatory)][string]$Racine, [Parameter(Mandatory)][string]$Chemin)
    $r = [System.IO.Path]::GetFullPath($Racine).Replace('\', '/').TrimEnd('/') + '/'
    $c = [System.IO.Path]::GetFullPath($Chemin).Replace('\', '/')
    if ($c.StartsWith($r, [System.StringComparison]::OrdinalIgnoreCase)) { return $c.Substring($r.Length) }
    return $c
}

function Read-Json {
    param([Parameter(Mandatory)][string]$Chemin)
    $t = (Read-TexteFichier -Chemin $Chemin).Texte
    return ($t | ConvertFrom-Json)
}

function Write-Json {
    param([Parameter(Mandatory)][string]$Chemin, [Parameter(Mandatory)]$Objet, [int]$Profondeur = 12)
    $json = $Objet | ConvertTo-Json -Depth $Profondeur
    Write-TexteFichier -Chemin $Chemin -Texte $json
}

function New-Liste { return , (New-Object System.Collections.Generic.List[object]) }

function Test-EstWindows {
    if ($PSVersionTable.PSVersion.Major -le 5) { return $true }
    return [bool]$IsWindows
}

function Get-DossierTelechargements {
    if (Test-EstWindows) {
        try {
            $cle = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'
            $v = (Get-ItemProperty -Path $cle -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
            if ($v -and (Test-Path -LiteralPath $v)) { return $v }
        }
        catch { }
        return (Join-Path $env:USERPROFILE 'Downloads')
    }
    return (Join-Path $HOME 'Downloads')
}

Export-ModuleMember -Function *
