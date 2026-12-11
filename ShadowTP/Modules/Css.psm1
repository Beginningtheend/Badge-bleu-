# ShadowTP - Css.psm1
# Analyseur CSS avec positions (commentaires, @media, regles, declarations),
# recherche de regles, edition chirurgicale, cascade simplifiee.

$script:RxCssJeton = New-Object System.Text.RegularExpressions.Regex(
    '\G(?:(?<c>/\*[\s\S]*?(?:\*/|\z))|(?<s>"(?:[^"\\\n]|\\.)*"?|''(?:[^''\\\n]|\\.)*''?)|(?<o>\{)|(?<f>\})|(?<p>;)|(?<a>[^{};/"'']+|/))',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)

$script:AtImbriques = @('media', 'supports', 'document', '-moz-document', 'layer', 'container', 'keyframes', '-webkit-keyframes')

function ConvertFrom-Css {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Texte, [string]$Chemin = '')
    $jetons = New-Object System.Collections.Generic.List[object]
    $pos = 0
    while ($pos -lt $Texte.Length) {
        $m = $script:RxCssJeton.Match($Texte, $pos)
        if (-not $m.Success -or $m.Length -eq 0) { break }
        $type = 'a'
        foreach ($g in 'c', 's', 'o', 'f', 'p') { if ($m.Groups[$g].Success) { $type = $g; break } }
        $jetons.Add(@{ T = $type; D = $m.Index; F = $m.Index + $m.Length; V = $m.Value })
        $pos = $m.Index + $m.Length
    }
    $feuille = @{
        Texte = $Texte; Chemin = $Chemin
        Items = (New-Object System.Collections.Generic.List[object])
        Regles = (New-Object System.Collections.Generic.List[object])
        Erreurs = (New-Object System.Collections.Generic.List[object])
        Ordre = 0
    }
    $etat = @{ I = 0 }
    Read-CssBloc -Feuille $feuille -Jetons $jetons -Etat $etat -Items $feuille.Items -Parent $null -FinAccolade $false
    return $feuille
}

function Read-CssBloc {
    param($Feuille, $Jetons, $Etat, $Items, $Parent, [bool]$FinAccolade)
    $t = $Feuille.Texte
    $debut = -1
    while ($Etat.I -lt $Jetons.Count) {
        $j = $Jetons[$Etat.I]
        if ($j.T -eq 'c') {
            if ($debut -lt 0) { $Items.Add(@{ Type = 'comment'; Start = $j.D; End = $j.F; Texte = $j.V; Parent = $Parent }) }
            $Etat.I++; continue
        }
        if ($j.T -eq 'f') {
            if ($FinAccolade) { return }
            Add-CssErreur -Feuille $Feuille -Message 'Accolade fermante en trop.' -Position $j.D
            $Etat.I++; $debut = -1; continue
        }
        if ($j.T -eq 'a' -and $debut -lt 0) {
            $m = [regex]::Match($j.V, '\S')
            if ($m.Success) { $debut = $j.D + $m.Index }
            $Etat.I++; continue
        }
        if ($j.T -eq 'p') {
            if ($debut -ge 0) {
                $txt = $t.Substring($debut, $j.D - $debut).Trim()
                if ($txt.StartsWith('@')) {
                    $mm = [regex]::Match($txt, '^@([a-zA-Z-]+)\s*(.*)$', 'Singleline')
                    $Items.Add(@{ Type = 'atrule'; Nom = $mm.Groups[1].Value.ToLowerInvariant(); Prelude = $mm.Groups[2].Value.Trim(); Start = $debut; End = $j.F; Bloc = $false; Items = (New-Object System.Collections.Generic.List[object]); Parent = $Parent })
                }
                else { Add-CssErreur -Feuille $Feuille -Message ('Texte inattendu : ' + $txt) -Position $debut }
            }
            $debut = -1; $Etat.I++; continue
        }
        if ($j.T -eq 'o') {
            if ($debut -lt 0) { $debut = $j.D }
            $prelude = $t.Substring($debut, $j.D - $debut)
            $preludeSansCom = [regex]::Replace($prelude, '/\*[\s\S]*?\*/', '').Trim()
            $Etat.I++
            if ($preludeSansCom.StartsWith('@')) {
                $mm = [regex]::Match($preludeSansCom, '^@([a-zA-Z-]+)\s*(.*)$', 'Singleline')
                $nom = $mm.Groups[1].Value.ToLowerInvariant()
                $at = @{ Type = 'atrule'; Nom = $nom; Prelude = $mm.Groups[2].Value.Trim(); Start = $debut; OuvreAcc = $j.D; FermeAcc = -1; End = -1; Bloc = $true; Items = (New-Object System.Collections.Generic.List[object]); Parent = $Parent; Decls = (New-Object System.Collections.Generic.List[object]) }
                if ($script:AtImbriques -contains $nom) {
                    Read-CssBloc -Feuille $Feuille -Jetons $Jetons -Etat $Etat -Items $at.Items -Parent $at -FinAccolade $true
                }
                else {
                    Read-CssDeclarations -Feuille $Feuille -Jetons $Jetons -Etat $Etat -Regle $at
                    $Etat.I--
                }
                if ($Etat.I -lt $Jetons.Count) { $at.FermeAcc = $Jetons[$Etat.I].D; $at.End = $Jetons[$Etat.I].F; $Etat.I++ }
                else { $at.FermeAcc = $t.Length; $at.End = $t.Length; Add-CssErreur -Feuille $Feuille -Message ('Bloc @' + $nom + ' non ferme.') -Position $debut }
                $Items.Add($at)
            }
            else {
                $Feuille.Ordre++
                $regle = @{ Type = 'rule'; Selecteur = $preludeSansCom; SelNorm = (Get-CssSelecteurNormalise $preludeSansCom); Start = $debut; SelFin = $debut + $prelude.TrimEnd().Length; OuvreAcc = $j.D; FermeAcc = -1; End = -1; Decls = (New-Object System.Collections.Generic.List[object]); Parent = $Parent; Ordre = $Feuille.Ordre; Media = '' }
                if ($null -ne $Parent -and $Parent.Nom -eq 'media') { $regle.Media = Get-CssMediaNormalise $Parent.Prelude }
                Read-CssDeclarations -Feuille $Feuille -Jetons $Jetons -Etat $Etat -Regle $regle
                if ($Etat.I -lt $Jetons.Count -and $Jetons[$Etat.I - 1].T -eq 'f') { }
                $Items.Add($regle)
                $Feuille.Regles.Add($regle)
            }
            $debut = -1
            continue
        }
        if ($j.T -eq 's' -and $debut -lt 0) { $debut = $j.D }
        $Etat.I++
    }
    if ($FinAccolade) { Add-CssErreur -Feuille $Feuille -Message 'Accolade fermante manquante.' -Position $t.Length }
}

function Read-CssDeclarations {
    # Lit les declarations jusqu'a l'accolade fermante (consommee).
    param($Feuille, $Jetons, $Etat, $Regle)
    $t = $Feuille.Texte
    $segDeb = -1
    while ($Etat.I -lt $Jetons.Count) {
        $j = $Jetons[$Etat.I]
        if ($j.T -eq 'c') { $Etat.I++; continue }
        if ($j.T -eq 'o') {
            # Accolade imbriquee inattendue (ex. regle dans une regle) : on saute le bloc.
            Add-CssErreur -Feuille $Feuille -Message ('Accolade ouvrante inattendue dans la regle ' + $Regle.Selecteur) -Position $j.D
            $prof = 1; $Etat.I++
            while ($Etat.I -lt $Jetons.Count -and $prof -gt 0) { if ($Jetons[$Etat.I].T -eq 'o') { $prof++ } elseif ($Jetons[$Etat.I].T -eq 'f') { $prof-- }; $Etat.I++ }
            $segDeb = -1
            continue
        }
        if ($j.T -eq 'p' -or $j.T -eq 'f') {
            if ($segDeb -ge 0) {
                $fin = $j.D
                $d = New-CssDeclaration -Texte $t -Debut $segDeb -Fin $fin -PointVirgule ($j.T -eq 'p')
                if ($null -ne $d) {
                    if ($j.T -eq 'p') { $d.End = $j.F }
                    $Regle.Decls.Add($d)
                }
                else { Add-CssErreur -Feuille $Feuille -Message ('Declaration invalide : ' + $t.Substring($segDeb, $fin - $segDeb).Trim()) -Position $segDeb }
            }
            $segDeb = -1
            if ($j.T -eq 'f') { $Regle.FermeAcc = $j.D; $Regle.End = $j.F; $Etat.I++; return }
            $Etat.I++; continue
        }
        if ($segDeb -lt 0) {
            $m = [regex]::Match($j.V, '\S')
            if ($m.Success) { $segDeb = $j.D + $m.Index }
        }
        $Etat.I++
    }
    $Regle.FermeAcc = $t.Length; $Regle.End = $t.Length
    Add-CssErreur -Feuille $Feuille -Message ('Regle non fermee : ' + $Regle.Selecteur) -Position $Regle.Start
}

function New-CssDeclaration {
    param([string]$Texte, [int]$Debut, [int]$Fin, [bool]$PointVirgule)
    $seg = $Texte.Substring($Debut, $Fin - $Debut)
    $segSans = [regex]::Replace($seg, '/\*[\s\S]*?\*/', { param($x) ' ' * $x.Value.Length })
    $i = $segSans.IndexOf(':')
    if ($i -lt 0) { return $null }
    $prop = $segSans.Substring(0, $i).Trim()
    if ($prop -eq '' -or $prop -match '\s') { return $null }
    $valBrut = $segSans.Substring($i + 1)
    $vDeb = $i + 1
    while ($vDeb -lt $segSans.Length -and [char]::IsWhiteSpace($segSans[$vDeb])) { $vDeb++ }
    $vFin = $segSans.TrimEnd().Length
    $important = $false
    $valeur = $segSans.Substring($vDeb, [math]::Max(0, $vFin - $vDeb))
    $mi = [regex]::Match($valeur, '\s*!\s*important\s*$', 'IgnoreCase')
    if ($mi.Success) { $important = $true; $valeur = $valeur.Substring(0, $mi.Index); $vFinVal = $vDeb + $mi.Index } else { $vFinVal = $vFin }
    return @{
        Prop = $prop.ToLowerInvariant(); Valeur = $valeur.Trim(); Important = $important
        Start = $Debut; End = $Debut + $vFin; ValStart = $Debut + $vDeb; ValEnd = $Debut + $vFinVal; PointVirgule = $PointVirgule
    }
}

function Add-CssErreur {
    param($Feuille, [string]$Message, [int]$Position)
    $ligne = 1
    for ($i = 0; $i -lt [math]::Min($Position, $Feuille.Texte.Length); $i++) { if ($Feuille.Texte[$i] -eq "`n") { $ligne++ } }
    $Feuille.Erreurs.Add(@{ Message = $Message; Ligne = $ligne; Position = $Position })
}

# --------------------------------------------------------------------------
# Normalisation
# --------------------------------------------------------------------------

function Get-CssSelecteurNormalise {
    param([string]$Selecteur)
    $s = [regex]::Replace($Selecteur.Trim(), '\s+', ' ')
    $s = [regex]::Replace($s, '\s*,\s*', ', ')
    $s = [regex]::Replace($s, '\s*([>+~])\s*', ' $1 ')
    $s = [regex]::Replace($s, '\s+', ' ')
    return $s.Trim()
}

function Get-CssMediaNormalise {
    param([string]$Prelude)
    if (-not $Prelude) { return '' }
    $p = $Prelude.ToLowerInvariant()
    $p = [regex]::Replace($p, '\s+', '')
    $p = $p.Replace('screenand', '')
    return $p
}

$script:CouleursNommees = @{
    'white' = '#ffffff'; 'black' = '#000000'; 'red' = '#ff0000'; 'green' = '#008000'; 'blue' = '#0000ff'; 'yellow' = '#ffff00'
    'gray' = '#808080'; 'grey' = '#808080'; 'orange' = '#ffa500'; 'purple' = '#800080'; 'pink' = '#ffc0cb'; 'brown' = '#a52a2a'
    'lightblue' = '#add8e6'; 'lightgray' = '#d3d3d3'; 'lightgrey' = '#d3d3d3'; 'darkblue' = '#00008b'; 'navy' = '#000080'
    'lightgreen' = '#90ee90'; 'darkgreen' = '#006400'; 'silver' = '#c0c0c0'; 'gold' = '#ffd700'; 'beige' = '#f5f5dc'
    'transparent' = 'transparent'; 'darkred' = '#8b0000'; 'cyan' = '#00ffff'; 'magenta' = '#ff00ff'; 'lime' = '#00ff00'
    'teal' = '#008080'; 'maroon' = '#800000'; 'olive' = '#808000'; 'aqua' = '#00ffff'; 'fuchsia' = '#ff00ff'; 'violet' = '#ee82ee'
    'lightyellow' = '#ffffe0'; 'darkgray' = '#a9a9a9'; 'darkgrey' = '#a9a9a9'; 'whitesmoke' = '#f5f5f5'; 'tomato' = '#ff6347'
    'coral' = '#ff7f50'; 'salmon' = '#fa8072'; 'skyblue' = '#87ceeb'; 'steelblue' = '#4682b4'; 'royalblue' = '#4169e1'
    'crimson' = '#dc143c'; 'indigo' = '#4b0082'; 'khaki' = '#f0e68c'; 'ivory' = '#fffff0'; 'lavender' = '#e6e6fa'
}

function ConvertTo-CssCouleurHex {
    param([string]$Valeur)
    $v = $Valeur.Trim().ToLowerInvariant()
    if ($script:CouleursNommees.ContainsKey($v)) { return $script:CouleursNommees[$v] }
    $m = [regex]::Match($v, '^#([0-9a-f]{3})$')
    if ($m.Success) { $h = $m.Groups[1].Value; return ('#' + $h[0] + $h[0] + $h[1] + $h[1] + $h[2] + $h[2]) }
    if ($v -match '^#[0-9a-f]{6}$') { return $v }
    $m = [regex]::Match($v, '^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)$')
    if ($m.Success) {
        if ($m.Groups[4].Success -and [double]::Parse($m.Groups[4].Value, [System.Globalization.CultureInfo]::InvariantCulture) -eq 0) { return 'transparent' }
        return ('#{0:x2}{1:x2}{2:x2}' -f [int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value)
    }
    return $null
}

function Get-CssValeurNormalisee {
    param([string]$Valeur)
    if ($null -eq $Valeur) { return '' }
    $v = $Valeur.Trim()
    $v = [regex]::Replace($v, '\s+', ' ')
    $v = [regex]::Replace($v, '\s*,\s*', ', ')
    $v = [regex]::Replace($v, '\(\s*', '(')
    $v = [regex]::Replace($v, '\s*\)', ')')
    $parts = New-Object System.Collections.Generic.List[string]
    $jetons = @([regex]::Matches($v, '"[^"]*",?|''[^'']*'',?|\S+') | ForEach-Object { $_.Value })
    foreach ($tok in $jetons) {
        $hex = $null
        if ($tok -notmatch '^["'']') { $hex = ConvertTo-CssCouleurHex ($tok.TrimEnd(',')) }
        if ($hex) { if ($tok.EndsWith(',')) { $hex += ',' }; $parts.Add($hex) }
        elseif ($tok -match '^["'']') { $parts.Add($tok) }
        else {
            $x = $tok.ToLowerInvariant()
            if ($x -match '^-?0(\.0+)?(px|em|rem|%|vh|vw|pt)?$') { $x = '0' }
            $parts.Add($x)
        }
    }
    return ($parts -join ' ').Replace("'", '"')
}

function Test-CssValeursEgales {
    param([string]$A, [string]$B)
    return ((Get-CssValeurNormalisee $A) -eq (Get-CssValeurNormalisee $B))
}

# --------------------------------------------------------------------------
# Recherche
# --------------------------------------------------------------------------

function Find-CssRegles {
    # Regles dont le selecteur normalise est identique. -Media '' = hors media query ; -Media '*' = partout.
    param([Parameter(Mandatory)]$Feuille, [Parameter(Mandatory)][string]$Selecteur, [string]$Media = '')
    $norm = Get-CssSelecteurNormalise $Selecteur
    $mn = $Media
    if ($Media -ne '*') { $mn = Get-CssMediaNormalise $Media }
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($regle in $Feuille.Regles) {
        if ($regle.SelNorm -ne $norm) { continue }
        if ($mn -ne '*' -and $regle.Media -ne $mn) { continue }
        if ($null -ne $regle.Parent -and $regle.Parent.Nom -ne 'media') { continue }
        $r.Add($regle)
    }
    return , $r
}

function Find-CssReglesContenant {
    # Regles dont la liste de selecteurs contient $Selecteur (ex. "th" dans "th, td").
    param($Feuille, [string]$Selecteur, [string]$Media = '')
    $norm = Get-CssSelecteurNormalise $Selecteur
    $mn = Get-CssMediaNormalise $Media
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($regle in $Feuille.Regles) {
        if ($Media -ne '*' -and $regle.Media -ne $mn) { continue }
        $parts = @($regle.SelNorm -split ', ')
        if ($parts -contains $norm) { $r.Add($regle) }
    }
    return , $r
}

function Get-CssDeclaration {
    # Derniere declaration de la propriete dans la regle (celle qui s'applique).
    param($Regle, [string]$Propriete)
    $p = $Propriete.ToLowerInvariant()
    $res = $null
    foreach ($d in $Regle.Decls) { if ($d.Prop -eq $p) { $res = $d } }
    return $res
}

function Get-CssValeur {
    # Valeur declaree pour (selecteur, propriete) : derniere regle identique qui la contient.
    param($Feuille, [string]$Selecteur, [string]$Propriete, [string]$Media = '')
    $val = $null
    foreach ($r in (Find-CssRegles -Feuille $Feuille -Selecteur $Selecteur -Media $Media)) {
        $d = Get-CssDeclaration -Regle $r -Propriete $Propriete
        if ($null -ne $d) { $val = $d.Valeur }
    }
    return $val
}

function Get-CssMediaBlocs {
    param($Feuille, [string]$Prelude)
    $mn = Get-CssMediaNormalise $Prelude
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($it in $Feuille.Items) { if ($it.Type -eq 'atrule' -and $it.Nom -eq 'media' -and (Get-CssMediaNormalise $it.Prelude) -eq $mn) { $r.Add($it) } }
    return , $r
}

# --------------------------------------------------------------------------
# Edition (renvoie des remplacements, appliques avec Invoke-Remplacements)
# --------------------------------------------------------------------------

function Get-CssUniteIndent {
    param([string]$Texte)
    $m = [regex]::Match($Texte, '(?m)^([ \t]+)[a-zA-Z-]+\s*:')
    if ($m.Success) {
        $v = $m.Groups[1].Value
        if ($v.StartsWith("`t")) { return "`t" }
        $all = [regex]::Matches($Texte, '(?m)^( +)[a-zA-Z-]+\s*:')
        $min = 99
        foreach ($x in $all) { if ($x.Groups[1].Value.Length -lt $min) { $min = $x.Groups[1].Value.Length } }
        if ($min -ge 2 -and $min -le 8) { return (' ' * $min) }
    }
    return '    '
}

function Get-CssLigneIndent {
    param([string]$Texte, [int]$Position)
    $d = $Texte.LastIndexOf("`n", [math]::Max(0, $Position - 1))
    $d = $d + 1
    if ($Position -eq 0) { $d = 0 }
    return ([regex]::Match($Texte.Substring($d), '^[ \t]*')).Value
}

function New-CssRemplacementDeclaration {
    # Fixe propriete: valeur dans une regle existante (remplace ou ajoute).
    param($Feuille, $Regle, [string]$Propriete, [string]$Valeur, [switch]$Important)
    $t = $Feuille.Texte
    $imp = ''
    if ($Important) { $imp = ' !important' }
    $d = Get-CssDeclaration -Regle $Regle -Propriete $Propriete
    if ($null -ne $d) {
        if ((Test-CssValeursEgales $d.Valeur $Valeur) -and ($d.Important -eq [bool]$Important)) { return $null }
        $finVal = $d.ValEnd
        if ($d.Important) { $finVal = $d.End }
        $txt = $Valeur + $imp
        if (-not $d.PointVirgule) { $txt += ';' }
        return (New-Remplacement -Debut $d.ValStart -Fin $finVal -Texte $txt)
    }
    $nl = "`n"; if ($t.IndexOf("`r`n") -ge 0) { $nl = "`r`n" }
    $unite = Get-CssUniteIndent $t
    $ligne = $Propriete + ': ' + $Valeur + $imp + ';'
    $corps = $t.Substring($Regle.OuvreAcc + 1, [math]::Max(0, $Regle.FermeAcc - $Regle.OuvreAcc - 1))
    $multiligne = $corps.Contains("`n")
    $prefixeVirgule = ''
    if ($Regle.Decls.Count -gt 0) {
        $der = $Regle.Decls[$Regle.Decls.Count - 1]
        if (-not $der.PointVirgule) { $prefixeVirgule = ';' }
    }
    if ($multiligne) {
        $indent = $null
        if ($Regle.Decls.Count -gt 0) { $indent = Get-CssLigneIndent -Texte $t -Position $Regle.Decls[$Regle.Decls.Count - 1].Start }
        if (-not $indent) { $indent = (Get-CssLigneIndent -Texte $t -Position $Regle.Start) + $unite }
        $avantFerm = $t.Substring(0, $Regle.FermeAcc)
        $idxNl = $avantFerm.LastIndexOf("`n")
        $entreDerEtFerm = $t.Substring([math]::Max($idxNl, $Regle.OuvreAcc + 1), $Regle.FermeAcc - [math]::Max($idxNl, $Regle.OuvreAcc + 1))
        if ($idxNl -gt $Regle.OuvreAcc -and $entreDerEtFerm.Trim() -eq '') {
            # Accolade fermante seule sur sa ligne : on insere une ligne avant.
            $ins = $idxNl + 1
            if ($Regle.Decls.Count -gt 0 -and $prefixeVirgule) {
                $der = $Regle.Decls[$Regle.Decls.Count - 1]
                return @((New-Remplacement -Debut $der.End -Fin $der.End -Texte ';'), (New-Remplacement -Debut $ins -Fin $ins -Texte ($indent + $ligne + $nl)))
            }
            return (New-Remplacement -Debut $ins -Fin $ins -Texte ($indent + $ligne + $nl))
        }
        $finDecl = $Regle.OuvreAcc + 1
        if ($Regle.Decls.Count -gt 0) { $finDecl = $Regle.Decls[$Regle.Decls.Count - 1].End }
        return (New-Remplacement -Debut $finDecl -Fin $finDecl -Texte ($prefixeVirgule + $nl + $indent + $ligne))
    }
    # Regle sur une seule ligne
    if ($corps.Trim() -eq '') {
        $indRegle = Get-CssLigneIndent -Texte $t -Position $Regle.Start
        return (New-Remplacement -Debut ($Regle.OuvreAcc + 1) -Fin $Regle.FermeAcc -Texte ($nl + $indRegle + $unite + $ligne + $nl + $indRegle))
    }
    $finDecl = $Regle.Decls[$Regle.Decls.Count - 1].End
    return (New-Remplacement -Debut $finDecl -Fin $finDecl -Texte ($prefixeVirgule + ' ' + $ligne))
}

function New-CssRemplacementSupprDeclaration {
    param($Feuille, $Regle, [string]$Propriete, [string]$Valeur = $null)
    $t = $Feuille.Texte
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($d in $Regle.Decls) {
        if ($d.Prop -ne $Propriete.ToLowerInvariant()) { continue }
        if ($Valeur -and -not (Test-CssValeursEgales $d.Valeur $Valeur)) { continue }
        $debL = $t.LastIndexOf("`n", [math]::Max(0, $d.Start - 1)) + 1
        $avant = $t.Substring($debL, $d.Start - $debL)
        $finL = $t.IndexOf("`n", $d.End)
        if ($finL -lt 0) { $finL = $t.Length }
        $apres = $t.Substring($d.End, $finL - $d.End)
        if ($avant.Trim() -eq '' -and $apres.Trim() -eq '' -and $debL -gt $Regle.OuvreAcc) {
            $fin = $finL
            if ($fin -lt $t.Length) { $fin++ }
            $r.Add((New-Remplacement -Debut $debL -Fin $fin -Texte ''))
        }
        else {
            $fin = $d.End
            while ($fin -lt $t.Length -and $t[$fin] -eq ' ') { $fin++ }
            $r.Add((New-Remplacement -Debut $d.Start -Fin $fin -Texte ''))
        }
    }
    return , $r
}

function Format-CssRegle {
    param([string]$Selecteur, $Declarations, [string]$Unite = '    ', [string]$Indent = '', [string]$Nl = "`n")
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append($Indent + $Selecteur + ' {' + $Nl)
    foreach ($d in $Declarations) {
        $imp = ''
        if ($d.Important) { $imp = ' !important' }
        [void]$sb.Append($Indent + $Unite + $d.Prop + ': ' + $d.Valeur + $imp + ';' + $Nl)
    }
    [void]$sb.Append($Indent + '}')
    return $sb.ToString()
}

function New-CssRemplacementNouvelleRegle {
    # Ajoute une regle. Position : 'fin' (avant les media queries finales), 'debut', 'finAbsolue'.
    param($Feuille, [string]$Selecteur, $Declarations, [string]$Media = '', [string]$Position = 'fin', [string]$Commentaire = '')
    $t = $Feuille.Texte
    $nl = "`n"; if ($t.IndexOf("`r`n") -ge 0) { $nl = "`r`n" }
    $unite = Get-CssUniteIndent $t
    $com = ''
    if ($Commentaire) { $com = '/* ' + $Commentaire + ' */' + $nl }
    if ($Media) {
        $blocs = Get-CssMediaBlocs -Feuille $Feuille -Prelude $Media
        if ($blocs.Count -gt 0) {
            $b = $blocs[$blocs.Count - 1]
            $indB = Get-CssLigneIndent -Texte $t -Position $b.Start
            $txt = Format-CssRegle -Selecteur $Selecteur -Declarations $Declarations -Unite $unite -Indent ($indB + $unite) -Nl $nl
            $avant = $t.Substring(0, $b.FermeAcc)
            $idxNl = $avant.LastIndexOf("`n")
            if ($idxNl -gt $b.OuvreAcc -and $t.Substring($idxNl, $b.FermeAcc - $idxNl).Trim() -eq '') {
                return (New-Remplacement -Debut ($idxNl + 1) -Fin ($idxNl + 1) -Texte ($txt + $nl))
            }
            return (New-Remplacement -Debut $b.FermeAcc -Fin $b.FermeAcc -Texte ($nl + $txt + $nl))
        }
        $txt = Format-CssRegle -Selecteur $Selecteur -Declarations $Declarations -Unite $unite -Indent $unite -Nl $nl
        $bloc = $com + '@media ' + $Media + ' {' + $nl + $txt + $nl + '}' + $nl
        return (New-CssInsertionFin -Texte $t -Bloc $bloc -Nl $nl)
    }
    $txt = $com + (Format-CssRegle -Selecteur $Selecteur -Declarations $Declarations -Unite $unite -Nl $nl) + $nl
    if ($Position -eq 'debut') {
        $p = 0
        # Apres les @charset / @import eventuels
        foreach ($it in $Feuille.Items) { if ($it.Type -eq 'atrule' -and -not $it.Bloc) { $p = $it.End } }
        if ($p -gt 0) { return (New-Remplacement -Debut $p -Fin $p -Texte ($nl + $nl + $txt.TrimEnd() )) }
        return (New-Remplacement -Debut 0 -Fin 0 -Texte ($txt + $nl))
    }
    if ($Position -eq 'fin') {
        # Avant le groupe de media queries situe en fin de fichier.
        $items = @($Feuille.Items | Where-Object { $_.Type -ne 'comment' })
        $k = $items.Count - 1
        while ($k -ge 0 -and $items[$k].Type -eq 'atrule' -and $items[$k].Nom -eq 'media') { $k-- }
        if ($k -lt $items.Count - 1 -and $k -ge 0) {
            $premierMedia = $items[$k + 1]
            $p = $premierMedia.Start
            # Remonter sur un commentaire qui precede immediatement la media query
            foreach ($it in $Feuille.Items) {
                if ($it.Type -eq 'comment' -and $it.End -le $p -and $it.Start -gt $items[$k].End -and $t.Substring($it.End, $p - $it.End).Trim() -eq '') { $p = $it.Start }
            }
            $deb = $t.LastIndexOf("`n", [math]::Max(0, $p - 1)) + 1
            return (New-Remplacement -Debut $deb -Fin $deb -Texte ($txt + $nl))
        }
    }
    return (New-CssInsertionFin -Texte $t -Bloc $txt -Nl $nl)
}

function New-CssInsertionFin {
    param([string]$Texte, [string]$Bloc, [string]$Nl)
    $fin = $Texte.Length
    $sansFin = $Texte.TrimEnd()
    $prefixe = ''
    if ($sansFin.Length -gt 0) { $prefixe = $Nl + $Nl }
    return (New-Remplacement -Debut $sansFin.Length -Fin $fin -Texte ($prefixe + $Bloc.TrimEnd() + $Nl))
}

function New-CssRemplacementSelecteur {
    param($Feuille, $Regle, [string]$NouveauSelecteur)
    return (New-Remplacement -Debut $Regle.Start -Fin $Regle.SelFin -Texte $NouveauSelecteur)
}

function New-CssRemplacementSupprRegle {
    param($Feuille, $Regle)
    $t = $Feuille.Texte
    $deb = $t.LastIndexOf("`n", [math]::Max(0, $Regle.Start - 1)) + 1
    $fin = $t.IndexOf("`n", $Regle.End)
    if ($fin -lt 0) { $fin = $t.Length } else { $fin++ }
    if ($t.Substring($deb, $Regle.Start - $deb).Trim() -ne '') { $deb = $Regle.Start }
    return (New-Remplacement -Debut $deb -Fin $fin -Texte '')
}

# --------------------------------------------------------------------------
# Cascade simplifiee (sans navigateur)
# --------------------------------------------------------------------------

function Test-CssMediaApplicable {
    param([string]$Media, [int]$Largeur = 1280)
    if (-not $Media) { return $true }
    $ok = $true
    foreach ($m in [regex]::Matches($Media, '\((min|max)-width:(\d+(?:\.\d+)?)px\)')) {
        $v = [double]::Parse($m.Groups[2].Value, [System.Globalization.CultureInfo]::InvariantCulture)
        if ($m.Groups[1].Value -eq 'max' -and $Largeur -gt $v) { $ok = $false }
        if ($m.Groups[1].Value -eq 'min' -and $Largeur -lt $v) { $ok = $false }
    }
    if ($Media -match 'print' -and $Media -notmatch 'screen') { $ok = $false }
    if ($Media -match 'prefers-color-scheme:dark') { $ok = $false }
    return $ok
}

function Get-CssCascade {
    # Valeur gagnante (declaree) d'une propriete pour un element, d'apres une liste de feuilles.
    # Renvoie @{ Valeur; Selecteur; Specificite; Feuille } ou $null.
    param([Parameter(Mandatory)]$Noeud, [Parameter(Mandatory)][string]$Propriete, [Parameter(Mandatory)]$Feuilles, [int]$Largeur = 1280)
    $meilleur = $null
    $rang = 0
    foreach ($f in $Feuilles) {
        foreach ($r in $f.Regles) {
            $rang++
            if (-not (Test-CssMediaApplicable -Media $r.Media -Largeur $Largeur)) { continue }
            $d = Get-CssDeclaration -Regle $r -Propriete $Propriete
            if ($null -eq $d) { continue }
            foreach ($sel in (Split-SelecteurListe $r.Selecteur)) {
                $sel = $sel.Trim()
                if (-not $sel) { continue }
                if (-not (Test-HtmlSelecteur -Noeud $Noeud -Selecteur $sel)) { continue }
                $spec = Get-Specificite $sel
                $cle = @([int]$d.Important, $spec[0], $spec[1], $spec[2], $rang)
                if ($null -eq $meilleur -or (Compare-CssCle $cle $meilleur.Cle) -ge 0) {
                    $meilleur = @{ Valeur = $d.Valeur; Selecteur = $sel; Specificite = $spec; Feuille = $f.Chemin; Cle = $cle; Regle = $r }
                }
            }
        }
    }
    return $meilleur
}

function Compare-CssCle {
    param($A, $B)
    for ($i = 0; $i -lt $A.Count; $i++) {
        if ($A[$i] -gt $B[$i]) { return 1 }
        if ($A[$i] -lt $B[$i]) { return -1 }
    }
    return 0
}

Export-ModuleMember -Function *
