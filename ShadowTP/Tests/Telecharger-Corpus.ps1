# ShadowTP - Telecharger-Corpus.ps1
# A lancer UNIQUEMENT pendant le developpement, avec Internet : telecharge les pages
# de TP, les documents de restitution et les dossiers de depart publies par le
# professeur, pour les tests. Ces fichiers ne sont PAS versionnes (Tests/Corpus est
# ignore par git) : ils restent la propriete de leur auteur.
param(
    [string]$Site = 'https://galocha.fr',
    [string]$Destination = (Join-Path $PSScriptRoot 'Corpus')
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$pages = @(
    'tp/html/1-premiere-page', 'tp/html/2-liens-images', 'tp/html/3-structure-semantique',
    'tp/html/4-tableaux', 'tp/html/5-premiers-pas-css', 'tp/html/6-modele-de-boite',
    'tp/html/7-flexbox', 'tp/html/8-entrainement', 'tp/html/8-page-complete',
    'tp/html/9-responsive', 'memo/html', 'memo/css'
)
$fichiers = @(
    'tp1-html-restitution.docx', 'tp2-html-restitution.docx', 'tp3-html-restitution.docx',
    'tp4-html-restitution.docx', 'tp5-html-restitution.docx', 'tp6-html-restitution.docx',
    'tp7-html-restitution.docx', 'tp8-html-restitution.docx', 'tp9-html-restitution.docx',
    'tp/html/mediatheque-depart-tp3.zip', 'tp/html/mediatheque-depart-tp4.zip',
    'tp/html/entrainement-depart.zip'
)
foreach ($d in @('pages', 'docx', 'zip')) { New-Item -ItemType Directory -Force -Path (Join-Path $Destination $d) | Out-Null }
$wc = New-Object System.Net.WebClient
$wc.Encoding = [System.Text.Encoding]::UTF8
foreach ($p in $pages) {
    $nom = ($p -replace '/', '_') + '.html'
    $cible = Join-Path (Join-Path $Destination 'pages') $nom
    $html = $wc.DownloadString("$Site/$p")
    # Meme en-tete que l'extension Chrome : l'adresse d'origine est conservee.
    $html = "<!-- ShadowTP url=$Site/$p -->`n" + $html
    [System.IO.File]::WriteAllText($cible, $html, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "page  $p"
}
foreach ($f in $fichiers) {
    $nom = Split-Path $f -Leaf
    if ($nom -like '*.zip') { $cible = Join-Path (Join-Path $Destination 'zip') $nom } else { $cible = Join-Path (Join-Path $Destination 'docx') $nom }
    $wc.DownloadFile("$Site/$f", $cible)
    Write-Host "fichier $f"
    if ($nom -like '*.zip') {
        $dest = Join-Path (Join-Path $Destination 'zip') ([System.IO.Path]::GetFileNameWithoutExtension($nom))
        if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::ExtractToDirectory($cible, $dest)
    }
}
Write-Host "Corpus pret dans $Destination"
