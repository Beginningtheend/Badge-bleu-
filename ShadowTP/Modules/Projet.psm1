# ShadowTP - Projet.psm1
# Modele du projet de l'eleve : pages HTML et feuilles CSS analysees, ecriture
# des fichiers modifies (sur la COPIE de travail uniquement).

function Open-Projet {
    param([Parameter(Mandatory)][string]$Racine)
    $racineAbs = (Resolve-Path -LiteralPath $Racine).ProviderPath
    $projet = @{
        Racine = $racineAbs
        Pages = [ordered]@{}
        Feuilles = [ordered]@{}
        Journal = (New-Object System.Collections.Generic.List[object])
        Nouveaux = (New-Object System.Collections.Generic.List[string])
    }
    foreach ($f in @(Get-ChildItem -LiteralPath $racineAbs -Recurse -File -Include '*.html', '*.htm' | Sort-Object FullName)) {
        if ($f.FullName -match '[\\/]\.shadowtp[\\/]|[\\/]node_modules[\\/]') { continue }
        $rel = Get-CheminRelatifProjet -Racine $racineAbs -Chemin $f.FullName
        $lu = Read-TexteFichier -Chemin $f.FullName
        $projet.Pages[$rel] = @{ Rel = $rel; Chemin = $f.FullName; Texte = $lu.Texte; BOM = $lu.BOM; Doc = (ConvertFrom-Html -Texte $lu.Texte -Chemin $f.FullName); Modifie = $false; Original = $lu.Texte }
    }
    foreach ($f in @(Get-ChildItem -LiteralPath $racineAbs -Recurse -File -Include '*.css' | Sort-Object FullName)) {
        if ($f.FullName -match '[\\/]\.shadowtp[\\/]|[\\/]node_modules[\\/]') { continue }
        $rel = Get-CheminRelatifProjet -Racine $racineAbs -Chemin $f.FullName
        $lu = Read-TexteFichier -Chemin $f.FullName
        $projet.Feuilles[$rel] = @{ Rel = $rel; Chemin = $f.FullName; Texte = $lu.Texte; BOM = $lu.BOM; Feuille = (ConvertFrom-Css -Texte $lu.Texte -Chemin $rel); Modifie = $false; Original = $lu.Texte }
    }
    return $projet
}

function Get-PagesRel { param($Projet) return @($Projet.Pages.Keys) }

function Set-PageTexte {
    param($Projet, [string]$Rel, [string]$Texte)
    $p = $Projet.Pages[$Rel]
    if ($p.Texte -eq $Texte) { return }
    $p.Texte = $Texte
    $p.Doc = ConvertFrom-Html -Texte $Texte -Chemin $p.Chemin
    $p.Modifie = $true
}

function Set-FeuilleTexte {
    param($Projet, [string]$Rel, [string]$Texte)
    $f = $Projet.Feuilles[$Rel]
    if ($f.Texte -eq $Texte) { return }
    $f.Texte = $Texte
    $f.Feuille = ConvertFrom-Css -Texte $Texte -Chemin $Rel
    $f.Modifie = $true
}

function New-FeuilleProjet {
    param($Projet, [string]$Rel, [string]$Texte = '')
    $chemin = Join-Path $Projet.Racine ($Rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    $Projet.Feuilles[$Rel] = @{ Rel = $Rel; Chemin = $chemin; Texte = $Texte; BOM = $false; Feuille = (ConvertFrom-Css -Texte $Texte -Chemin $Rel); Modifie = $true; Original = $null }
    $Projet.Nouveaux.Add($Rel)
    return $Projet.Feuilles[$Rel]
}

function New-PageProjet {
    param($Projet, [string]$Rel, [string]$Texte)
    $chemin = Join-Path $Projet.Racine ($Rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    $Projet.Pages[$Rel] = @{ Rel = $Rel; Chemin = $chemin; Texte = $Texte; BOM = $false; Doc = (ConvertFrom-Html -Texte $Texte -Chemin $chemin); Modifie = $true; Original = $null }
    $Projet.Nouveaux.Add($Rel)
    return $Projet.Pages[$Rel]
}

function Save-Projet {
    # Ecrit les fichiers modifies. Renvoie la liste des fichiers ecrits.
    param($Projet)
    $ecrits = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Projet.Pages.Values) {
        if (-not $p.Modifie) { continue }
        Write-TexteFichier -Chemin $p.Chemin -Texte (Remove-HtmlMarqueurs $p.Texte) -BOM:$p.BOM
        $p.Modifie = $false
        $ecrits.Add($p.Rel)
    }
    foreach ($f in $Projet.Feuilles.Values) {
        if (-not $f.Modifie) { continue }
        Write-TexteFichier -Chemin $f.Chemin -Texte $f.Texte -BOM:$f.BOM
        $f.Modifie = $false
        $ecrits.Add($f.Rel)
    }
    return , $ecrits
}

function Get-FeuillesLiees {
    # Feuilles CSS (chemins relatifs au projet) liees par une page.
    param($Projet, [string]$PageRel)
    $p = $Projet.Pages[$PageRel]
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($l in (Select-Html -Doc $p.Doc -Selecteur 'link[href]')) {
        $rel = [string]$l.Attrs['rel']
        if ($rel -notmatch 'stylesheet') { continue }
        $href = [string]$l.Attrs['href']
        if ($href -match '^(https?:)?//') { continue }
        $cible = Resolve-CheminLien -Projet $Projet -PageRel $PageRel -Href $href
        if ($cible) { $r.Add($cible) }
    }
    return , $r
}

function Resolve-CheminLien {
    # Chemin relatif au projet d'une ressource designee par href depuis une page.
    param($Projet, [string]$PageRel, [string]$Href)
    $h = ($Href -split '[?#]')[0]
    if (-not $h) { return $null }
    $dossier = Split-Path -Parent ($PageRel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    $abs = [System.IO.Path]::GetFullPath((Join-Path (Join-Path $Projet.Racine $dossier) ([System.Uri]::UnescapeDataString($h).Replace('/', [System.IO.Path]::DirectorySeparatorChar))))
    return (Get-CheminRelatifProjet -Racine $Projet.Racine -Chemin $abs)
}

function Get-FeuillePrincipale {
    # La feuille liee par le plus de pages ; sinon css/style.css (a creer).
    param($Projet)
    $compte = @{}
    foreach ($rel in $Projet.Pages.Keys) {
        foreach ($f in (Get-FeuillesLiees -Projet $Projet -PageRel $rel)) {
            if ($compte.ContainsKey($f)) { $compte[$f]++ } else { $compte[$f] = 1 }
        }
    }
    if ($compte.Count -gt 0) {
        $max = ($compte.GetEnumerator() | Sort-Object -Property Value -Descending | Select-Object -First 1).Key
        return $max
    }
    foreach ($k in $Projet.Feuilles.Keys) { if ($k -match '(^|/)style\.css$') { return $k } }
    if ($Projet.Feuilles.Count -gt 0) { return @($Projet.Feuilles.Keys)[0] }
    return 'css/style.css'
}

function Get-PagesUtilisant {
    # Pages qui lient une feuille donnee.
    param($Projet, [string]$FeuilleRel)
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($rel in $Projet.Pages.Keys) {
        if ((Get-FeuillesLiees -Projet $Projet -PageRel $rel) -contains $FeuilleRel) { $r.Add($rel) }
    }
    if ($r.Count -eq 0) { foreach ($rel in $Projet.Pages.Keys) { $r.Add($rel) } }
    return , $r
}

function Select-Projet {
    # Elements correspondant a un selecteur dans un ensemble de pages : liste de @{ Page; Noeud }.
    param($Projet, [string]$Selecteur, [string[]]$Pages = $null)
    if ($null -eq $Pages -or $Pages.Count -eq 0) { $Pages = @($Projet.Pages.Keys) }
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($rel in $Pages) {
        if (-not $Projet.Pages.Contains($rel)) { continue }
        foreach ($n in (Select-Html -Doc $Projet.Pages[$rel].Doc -Selecteur $Selecteur)) { $r.Add(@{ Page = $rel; Noeud = $n }) }
    }
    return , $r
}

function Get-MotsCles {
    param([string]$Texte)
    $vides = @('de', 'du', 'des', 'la', 'le', 'les', 'mon', 'ma', 'mes', 'un', 'une', 'et', 'a', 'au', 'aux', 'en', 'page', 'html', 'votre', 'vos', 'l', 'd')
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($m in ((ConvertTo-TexteNormalise $Texte) -split "[^a-z0-9]+")) {
        if ($m.Length -lt 2 -or $vides -contains $m) { continue }
        if (-not $r.Contains($m)) { $r.Add($m) }
    }
    return , $r
}

function Find-PagesDansTexte {
    # Pages mentionnees dans un texte (normalise ou non). Renvoie une liste de chemins relatifs,
    # ou '*' pour toutes les pages.
    param($Projet, [string]$Texte, $Codes = $null)
    $n = ConvertTo-TexteNormalise $Texte
    $r = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Codes) {
        foreach ($c in $Codes) {
            if ($c.Type -ne 'FICH' -or $c.Valeur -notmatch '\.html?$') { continue }
            foreach ($rel in $Projet.Pages.Keys) {
                if ($rel -eq $c.Valeur -or $rel.EndsWith('/' + $c.Valeur)) { if (-not $r.Contains($rel)) { $r.Add($rel) } }
            }
        }
    }
    foreach ($m in [regex]::Matches($n, '([a-z0-9_-]+(?:/[a-z0-9_-]+)*\.html?)')) {
        foreach ($rel in $Projet.Pages.Keys) {
            if ($rel -eq $m.Groups[1].Value -or $rel.EndsWith('/' + $m.Groups[1].Value)) { if (-not $r.Contains($rel)) { $r.Add($rel) } }
        }
    }
    if ($r.Count -gt 0) { return , $r }
    $regles = Get-Regles
    foreach ($p in $regles.Pages) {
        $mot = ConvertTo-TexteNormalise $p.Mot
        if ($n -match ('(^|[^a-z])' + [regex]::Escape($mot) + '($|[^a-z])')) {
            if ($p.Fichier -eq '*') { $r.Clear(); $r.Add('*'); return , $r }
            foreach ($rel in $Projet.Pages.Keys) { if ($rel -eq $p.Fichier -and -not $r.Contains($rel)) { $r.Add($rel) } }
        }
    }
    foreach ($rel in $Projet.Pages.Keys) {
        $stem = [System.IO.Path]::GetFileNameWithoutExtension($rel)
        $mots = Get-MotsCles $stem
        if ($mots.Count -eq 0) { continue }
        $tous = $true
        foreach ($m in $mots) {
            $variantes = @($m)
            if ($m.EndsWith('s')) { $variantes += $m.TrimEnd('s') } else { $variantes += ($m + 's') }
            $ok = $false
            foreach ($v in $variantes) { if ($n -match ('(^|[^a-z])' + [regex]::Escape($v) + '($|[^a-z])')) { $ok = $true } }
            if (-not $ok) { $tous = $false; break }
        }
        if ($tous -and -not $r.Contains($rel)) { $r.Add($rel) }
    }
    return , $r
}

function Get-ClassesProjet {
    param($Projet)
    $r = @{}
    foreach ($p in $Projet.Pages.Values) {
        foreach ($e in $p.Doc.Elements) {
            foreach ($c in (Get-HtmlClasses $e)) { $r[$c] = $true }
        }
    }
    return $r
}

Export-ModuleMember -Function *
