# ShadowTP - Valeurs.psm1
# Extraction des valeurs dans le texte des consignes : codes en ligne types,
# longueurs, couleurs (francais -> CSS), nombres en lettres, cotes.
# Correspondance des propositions avec la bibliotheque de descripteurs (Regles/).

$script:Regles = $null
$script:DossierRegles = Join-Path (Split-Path -Parent $PSScriptRoot) 'Regles'

function Set-DossierRegles { param([string]$Chemin) $script:DossierRegles = $Chemin; $script:Regles = $null }

function Get-Regles {
    if ($null -ne $script:Regles) { return $script:Regles }
    $v = Read-Json (Join-Path $script:DossierRegles 'valeurs.json')
    $d = Read-Json (Join-Path $script:DossierRegles 'descripteurs.json')
    $l = Read-Json (Join-Path $script:DossierRegles 'lexique.json')
    $couleurs = @{}
    foreach ($p in $v.couleurs.PSObject.Properties) { $couleurs[$p.Name] = [string]$p.Value }
    $nombres = @{}
    foreach ($p in $v.nombres.PSObject.Properties) { $nombres[$p.Name] = [int]$p.Value }
    $cotes = @{}
    foreach ($p in $v.cotes.PSObject.Properties) { $cotes[$p.Name] = [string]$p.Value }
    $couleursCss = @{}
    foreach ($c in $v.couleursCss) { $couleursCss[[string]$c] = $true }
    # Alternance des couleurs francaises, les plus longues d'abord.
    $mots = @($couleurs.Keys | Sort-Object -Property Length -Descending | ForEach-Object { [regex]::Escape($_) })
    $altCouleur = ($mots -join '|')
    $macros = @{
        'COUL' = '(?<coul>' + [char]0x27E6 + 'COUL:\d+' + [char]0x27E7 + '|' + $altCouleur + ')'
        'COUL2' = '(?<coul2>' + [char]0x27E6 + 'COUL:\d+' + [char]0x27E7 + '|' + $altCouleur + ')'
        'LONG' = '(?<long>' + [char]0x27E6 + 'LONG:\d+' + [char]0x27E7 + '|-?\d+(?:[.,]\d+)?\s*(?:px|pixels?|%|pour ?cent|em|rem|vh|vw))'
        'LONG2' = '(?<long2>' + [char]0x27E6 + 'LONG:\d+' + [char]0x27E7 + '|-?\d+(?:[.,]\d+)?\s*(?:px|pixels?|%|pour ?cent|em|rem|vh|vw))'
        'LONGS' = '(?<longs>' + [char]0x27E6 + 'LONG:\d+' + [char]0x27E7 + '|-?\d+(?:[.,]\d+)?\s*(?:px|pixels?|%|em|rem|vh|vw)(?:\s+-?\d+(?:[.,]\d+)?\s*(?:px|pixels?|%|em|rem|vh|vw)){0,3})'
        'COTE' = '(?<cote>haut|bas|gauche|droite)'
        'TXT' = '(?<txt>' + [char]0x27E6 + '(?:TXT|COUL|SEL|LONG|DECL):\d+' + [char]0x27E7 + ')'
        'N' = '(?<n>\d+|un|une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|douze|vingt)'
    }
    $desc = New-Object System.Collections.Generic.List[object]
    foreach ($r in $d.regles) { $desc.Add((ConvertTo-RegleCompilee -Regle $r -Macros $macros)) }
    $phr = New-Object System.Collections.Generic.List[object]
    foreach ($r in $d.phrases) { $phr.Add((ConvertTo-RegleCompilee -Regle $r -Macros $macros)) }
    $termes = New-Object System.Collections.Generic.List[object]
    foreach ($t in $l.termes) {
        foreach ($m in $t.mots) { $termes.Add(@{ Mot = [string]$m; Selecteur = [string]$t.selecteur; Strategie = [string]$t.strategie; Conteneur = [string]$t.conteneur }) }
    }
    $termesTries = @($termes | Sort-Object -Property @{ Expression = { $_.Mot.Length }; Descending = $true })
    $pages = New-Object System.Collections.Generic.List[object]
    foreach ($p in $l.pages) { foreach ($m in $p.mots) { $pages.Add(@{ Mot = [string]$m; Fichier = [string]$p.fichier }) } }
    $script:Regles = @{
        Couleurs = $couleurs; Nombres = $nombres; Cotes = $cotes; CouleursCss = $couleursCss
        Descripteurs = $desc; Phrases = $phr; Termes = $termesTries; Pages = $pages; Macros = $macros
    }
    return $script:Regles
}

function ConvertTo-RegleCompilee {
    param($Regle, $Macros)
    $motif = [string]$Regle.motif
    foreach ($k in ($Macros.Keys | Sort-Object -Property Length -Descending)) { $motif = $motif.Replace('{' + $k + '}', $Macros[$k]) }
    $css = [ordered]@{}
    if ($null -ne $Regle.css) { foreach ($p in $Regle.css.PSObject.Properties) { $css[$p.Name] = [string]$p.Value } }
    $conf = 'certaine'
    if ($Regle.confiance) { $conf = [string]$Regle.confiance }
    return @{
        Id = [string]$Regle.id; Rx = (New-Object System.Text.RegularExpressions.Regex($motif)); Css = $css
        Special = [string]$Regle.special; Confiance = $conf; Contexte = [string]$Regle.contexte
    }
}

# --------------------------------------------------------------------------
# Codes en ligne
# --------------------------------------------------------------------------

function Get-TypeCode {
    # Classe un code en ligne : COUL, LONG, DECL, SEL, FICH, HTML, TXT.
    param([string]$Code)
    $c = $Code.Trim()
    $r = Get-Regles
    if ($c -match '^#[0-9a-fA-F]{3}([0-9a-fA-F]{3})?([0-9a-fA-F]{2})?$' -or $c -match '^rgba?\(' -or $c -match '^hsla?\(') { return 'COUL' }
    if ($r.CouleursCss.ContainsKey($c.ToLowerInvariant())) { return 'COUL' }
    if ($c -match '^-?\d+(\.\d+)?(px|%|em|rem|vh|vw|fr|pt)?(\s+-?\d+(\.\d+)?(px|%|em|rem|vh|vw|fr|pt)?){0,3}$' -and $c -match '\d') { return 'LONG' }
    if ($c -match '^auto$|^0 auto$') { return 'LONG' }
    if ($c -match '^<[a-zA-Z!/]') { return 'HTML' }
    if ($c -match '^[a-zA-Z-]+\s*:\s*[^:]+;?$' -and $c -notmatch '^[a-z]+:\w+\(' -and $c -notmatch '^https?:') { return 'DECL' }
    if ($c -match '^[\w./-]+\.(html?|css|js|png|jpe?g|svg|gif|webp|docx|pdf|zip|txt)$') { return 'FICH' }
    if ($c -match '^@media') { return 'SEL' }
    if ($c -match '^[.#]?-?[_a-zA-Z][\w-]*(\s*[>+~]?\s*[.#]?[_a-zA-Z*][\w-]*)*(:[\w-]+(\([^)]*\))?)*$') {
        # Un mot simple peut etre un nom de balise/classe ou du texte : on garde SEL pour les
        # balises connues, les classes (.x) et identifiants (#x), et les combinaisons.
        if ($c -match '^[.#]' -or $c -match '\s' -or $c -match ':' -or (Test-NomBalise $c)) { return 'SEL' }
    }
    if ($c -match '^\*$') { return 'SEL' }
    return 'TXT'
}

$script:BalisesConnues = @{}
foreach ($t in 'html', 'head', 'body', 'title', 'meta', 'link', 'style', 'script', 'header', 'nav', 'main', 'section', 'article', 'aside', 'footer', 'div', 'span', 'p', 'a', 'img', 'ul', 'ol', 'li', 'dl', 'dt', 'dd', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'strong', 'em', 'b', 'i', 'u', 'br', 'hr', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td', 'caption', 'form', 'input', 'label', 'button', 'select', 'option', 'textarea', 'fieldset', 'legend', 'figure', 'figcaption', 'time', 'blockquote', 'pre', 'code', 'video', 'audio', 'source', 'iframe', 'small', 'mark', 'abbr', 'cite', 'q', 'sup', 'sub', 'details', 'summary') { $script:BalisesConnues[$t] = $true }

function Test-NomBalise { param([string]$Nom) return $script:BalisesConnues.ContainsKey($Nom.ToLowerInvariant()) }

function ConvertTo-TexteMarque {
    # Remplace les codes en ligne par des marqueurs types et normalise le texte.
    # Renvoie @{ Texte; Codes = liste de @{ Type; Valeur } }
    param([string]$Texte)
    $codes = New-Object System.Collections.Generic.List[object]
    $o = [string][char]0x27E6; $f = [string][char]0x27E7
    $sortie = [regex]::Replace($Texte, '`([^`]*)`', {
            param($m)
            $v = $m.Groups[1].Value
            $type = Get-TypeCode $v
            $codes.Add(@{ Type = $type; Valeur = $v })
            return (' ' + $o + ($codes.Count - 1) + $f + ' ')
        })
    $n = ConvertTo-TexteNormalise $sortie
    $n = [regex]::Replace($n, ([regex]::Escape($o)) + '(\d+)' + ([regex]::Escape($f)), { param($m) $o + $codes[[int]$m.Groups[1].Value].Type + ':' + $m.Groups[1].Value + $f })
    # Unites et ecritures usuelles
    $n = [regex]::Replace($n, '(\d)\s*(px|pixels?)\b', '$1 px')
    $n = [regex]::Replace($n, '\s+', ' ').Trim()
    return @{ Texte = $n; Codes = $codes }
}

function Get-CodeMarqueur {
    param([string]$Marqueur, $Codes)
    $m = [regex]::Match($Marqueur, ([string][char]0x27E6) + '(\w+):(\d+)' + ([string][char]0x27E7))
    if (-not $m.Success) { return $null }
    return $Codes[[int]$m.Groups[2].Value]
}

function Get-CodesDansTexte {
    # Codes presents dans un fragment de texte marque.
    param([string]$Fragment, $Codes, [string]$Type = '')
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($m in [regex]::Matches($Fragment, ([string][char]0x27E6) + '(\w+):(\d+)' + ([string][char]0x27E7))) {
        $c = $Codes[[int]$m.Groups[2].Value]
        if (-not $Type -or $c.Type -eq $Type) { $r.Add($c) }
    }
    return , $r
}

function Remove-Marqueurs {
    param([string]$Texte, $Codes)
    return [regex]::Replace($Texte, ([string][char]0x27E6) + '(\w+):(\d+)' + ([string][char]0x27E7), { param($m) $Codes[[int]$m.Groups[2].Value].Valeur })
}

# --------------------------------------------------------------------------
# Valeurs
# --------------------------------------------------------------------------

function ConvertTo-Nombre {
    param([string]$Mot)
    $r = Get-Regles
    $m = (ConvertTo-TexteNormalise $Mot)
    $n = 0
    if ([int]::TryParse($m, [ref]$n)) { return $n }
    if ($r.Nombres.ContainsKey($m)) { return $r.Nombres[$m] }
    if ($m -match '^vingt-(\w+)$' -and $r.Nombres.ContainsKey($Matches[1])) { return 20 + $r.Nombres[$Matches[1]] }
    if ($m -match '^trente-(\w+)$' -and $r.Nombres.ContainsKey($Matches[1])) { return 30 + $r.Nombres[$Matches[1]] }
    return $null
}

function ConvertTo-Longueur {
    # "24 px", "24 pixels", "50 pour cent" -> "24px", "50%"
    param([string]$Texte)
    $t = $Texte.Trim()
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($t, '(-?\d+(?:[.,]\d+)?)\s*(px|pixels?|%|pour ?cent|em|rem|vh|vw|fr|pt)?')) {
        $nb = $m.Groups[1].Value.Replace(',', '.')
        $u = $m.Groups[2].Value
        if ($u -match '^pix|^px') { $u = 'px' } elseif ($u -match '^pour') { $u = '%' }
        if ($nb -eq '0') { $u = '' }
        $parts.Add($nb + $u)
    }
    return ($parts -join ' ')
}

function ConvertTo-CouleurCss {
    param([string]$Texte)
    $r = Get-Regles
    $t = (ConvertTo-TexteNormalise $Texte)
    if ($r.Couleurs.ContainsKey($t)) { return $r.Couleurs[$t] }
    return $Texte.Trim()
}

function Resolve-ValeurGroupe {
    # Convertit la valeur capturee par une macro en valeur CSS.
    param([string]$Nom, [string]$Valeur, $Codes)
    $v = $Valeur.Trim()
    if ($v.StartsWith([string][char]0x27E6)) {
        $c = Get-CodeMarqueur -Marqueur $v -Codes $Codes
        if ($null -ne $c) {
            $x = $c.Valeur.Trim().TrimEnd(';').Trim()
            if ($c.Type -eq 'DECL') { $x = ($x -split ':', 2)[1].Trim() }
            return $x
        }
    }
    switch -regex ($Nom) {
        '^coul' { return (ConvertTo-CouleurCss $v) }
        '^long' { return (ConvertTo-Longueur $v) }
        '^cote' { return (Get-Regles).Cotes[$v] }
        '^n$' { return [string](ConvertTo-Nombre $v) }
    }
    return $v
}

# --------------------------------------------------------------------------
# Decoupage
# --------------------------------------------------------------------------

function Split-Phrases {
    # Coupe un texte marque en phrases (point, point-virgule, deux-points suivis de majuscule exclus).
    param([string]$Texte)
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($p in [regex]::Split($Texte, '(?<!\d)\.(?!\d)|;|!|\?')) {
        $x = $p.Trim()
        if ($x) { $r.Add($x) }
    }
    return , $r
}

function Split-Propositions {
    # Coupe une phrase en propositions : virgules, " et ", " ni " (avec reprise de "sans").
    param([string]$Phrase)
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($morceau in ($Phrase -split ',')) {
        $m = $morceau.Trim()
        if (-not $m) { continue }
        $sous = @($m -split '\s+(?:et|puis)\s+(?=(?:sans|avec|un|une|le|la|les|des|du|fond|texte|textes|police|taille|bordure|padding|marge|trait|centre|italique|gras|' + [char]0x27E6 + '))')
        foreach ($s in $sous) {
            $s = $s.Trim()
            if (-not $s) { continue }
            if ($s -match '^(sans|aucun|aucune|pas de)\s+(.+?)\s+ni\s+(.+)$') {
                $r.Add($Matches[1] + ' ' + $Matches[2]); $r.Add($Matches[1] + ' ' + $Matches[3])
            }
            else { $r.Add($s) }
        }
    }
    return , $r
}

function Find-Descripteur {
    # Cherche la regle de descripteur correspondant a une proposition marquee.
    # Renvoie @{ Regle; Css (ordered); Special; Groupes; Confiance } ou $null.
    param([string]$Proposition, $Codes, [switch]$AvecSujet)
    $r = Get-Regles
    $p = $Proposition.Trim().TrimEnd(':').Trim()
    $p = [regex]::Replace($p, '^(?:et|avec|puis)\s+', '')
    foreach ($regle in $r.Descripteurs) {
        if ($regle.Contexte -eq 'sujet' -and -not $AvecSujet) { continue }
        $m = $regle.Rx.Match($p)
        if (-not $m.Success) { continue }
        $groupes = @{}
        foreach ($nom in $regle.Rx.GetGroupNames()) {
            if ($nom -match '^\d+$') { continue }
            if ($m.Groups[$nom].Success) { $groupes[$nom] = $m.Groups[$nom].Value }
        }
        $css = [ordered]@{}
        $ok = $true
        foreach ($prop in $regle.Css.Keys) {
            $val = $regle.Css[$prop]
            $propFinale = $prop
            foreach ($g in $groupes.Keys) {
                $vg = Resolve-ValeurGroupe -Nom $g -Valeur $groupes[$g] -Codes $Codes
                $val = $val.Replace('{' + $g + '}', $vg)
                $propFinale = $propFinale.Replace('{' + $g + '}', $vg)
            }
            if ($val -match '\{\w+\}' -or $propFinale -match '\{\w+\}') { $ok = $false; break }
            $css[$propFinale] = $val
        }
        if (-not $ok) { continue }
        # Verification de type : une couleur doit etre une couleur, une longueur une longueur.
        if ($groupes.ContainsKey('coul')) {
            $c = $groupes['coul']
            if ($c.StartsWith([string][char]0x27E6) -and (Get-CodeMarqueur $c $Codes).Type -ne 'COUL') { continue }
        }
        return @{ Regle = $regle.Id; Css = $css; Special = $regle.Special; Groupes = $groupes; Confiance = $regle.Confiance }
    }
    return $null
}

function Find-Phrase {
    # Motifs portant sur une phrase entiere (A a gauche, B a droite ; A au-dessus de B...).
    param([string]$Phrase)
    $r = Get-Regles
    foreach ($regle in $r.Phrases) {
        $m = $regle.Rx.Match($Phrase.Trim())
        if ($m.Success) {
            $g = @{}
            foreach ($nom in $regle.Rx.GetGroupNames()) { if ($nom -notmatch '^\d+$' -and $m.Groups[$nom].Success) { $g[$nom] = $m.Groups[$nom].Value.Trim() } }
            return @{ Regle = $regle.Id; Special = $regle.Special; Groupes = $g }
        }
    }
    return $null
}

function ConvertFrom-DeclarationsCode {
    # "display: flex; gap: 24px" -> liste ordonnee de @{ Prop; Valeur; Important }
    param([string]$Code)
    $r = New-Object System.Collections.Generic.List[object]
    $sans = [regex]::Replace($Code, '/\*[\s\S]*?\*/', '')
    foreach ($d in ($sans -split ';')) {
        $i = $d.IndexOf(':')
        if ($i -lt 1) { continue }
        $p = $d.Substring(0, $i).Trim().ToLowerInvariant()
        $v = $d.Substring($i + 1).Trim()
        if ($p -notmatch '^-?[a-z][a-z0-9-]*$' -or -not $v) { continue }
        $imp = $false
        if ($v -match '!\s*important$') { $imp = $true; $v = ($v -replace '\s*!\s*important$', '').Trim() }
        $r.Add(@{ Prop = $p; Valeur = $v; Important = $imp })
    }
    return , $r
}

Export-ModuleMember -Function *
