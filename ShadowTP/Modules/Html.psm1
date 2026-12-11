# ShadowTP - Html.psm1
# Analyseur HTML tolerant (regles simplifiees du HTML5), moteur de selecteurs CSS,
# et editions "chirurgicales" : le texte d'origine est conserve, seules les zones
# modifiees changent (indentation et mise en forme de l'eleve preservees).

$script:Vides = @{}
foreach ($t in 'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr') { $script:Vides[$t] = $true }
$script:TexteBrut = @{ 'script' = $true; 'style' = $true; 'textarea' = $true; 'title' = $true }
$script:FermeP = @{}
foreach ($t in 'address', 'article', 'aside', 'blockquote', 'details', 'div', 'dl', 'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hr', 'main', 'menu', 'nav', 'ol', 'p', 'pre', 'section', 'table', 'ul') { $script:FermeP[$t] = $true }
$script:FinOptionnelle = @{}
foreach ($t in 'html', 'head', 'body', 'p', 'li', 'dt', 'dd', 'option', 'optgroup', 'tr', 'td', 'th', 'thead', 'tbody', 'tfoot', 'colgroup', 'rt', 'rp') { $script:FinOptionnelle[$t] = $true }
$script:Blocs = @{}
foreach ($t in 'address', 'article', 'aside', 'blockquote', 'body', 'details', 'dialog', 'dd', 'div', 'dl', 'dt', 'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hr', 'html', 'li', 'main', 'nav', 'ol', 'p', 'pre', 'section', 'table', 'ul', 'thead', 'tbody', 'tfoot', 'tr', 'td', 'th', 'caption', 'head', 'title', 'meta', 'link', 'style', 'script') { $script:Blocs[$t] = $true }

$script:RxJeton = New-Object System.Text.RegularExpressions.Regex(
    '\G(?:(?<comment><!--[\s\S]*?(?:-->|\z))|(?<doctype><![dD][oO][cC][tT][yY][pP][eE][^>]*>)|(?<bogus><![^>]*>|<\?[^>]*>)|(?<endtag></(?<etag>[a-zA-Z][a-zA-Z0-9:-]*)[^>]*>)|(?<starttag><(?<tag>[a-zA-Z][a-zA-Z0-9:-]*)(?<attrs>(?:[^>"'']|"[^"]*"|''[^'']*'')*)>)|(?<text>[^<]+|<))',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)
$script:RxAttr = New-Object System.Text.RegularExpressions.Regex(
    '([^\s"''>/=]+)(?:\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s"''=<>`]+)))?',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)

function New-HtmlNoeud {
    param([string]$Type, [string]$Tag = '', [int]$Start = 0)
    return @{
        Type = $Type; Tag = $Tag; Start = $Start; OpenEnd = $Start; Close = -1; End = $Start
        Attrs = [ordered]@{}; AttrSpans = (New-Object System.Collections.Generic.List[object])
        Children = (New-Object System.Collections.Generic.List[object]); Parent = $null
        Implicite = $false; Texte = $null; AutoFerme = $false; Ordre = 0
    }
}

function Get-HtmlLigneColonne {
    param($Doc, [int]$Position)
    $ls = $Doc.DebutsLignes
    $lo = 0; $hi = $ls.Count - 1
    while ($lo -lt $hi) {
        $mid = [int][math]::Floor(($lo + $hi + 1) / 2)
        if ($ls[$mid] -le $Position) { $lo = $mid } else { $hi = $mid - 1 }
    }
    return @{ Ligne = $lo + 1; Colonne = $Position - $ls[$lo] + 1 }
}

function Add-HtmlErreur {
    param($Doc, [string]$Code, [string]$Message, [int]$Position)
    $lc = Get-HtmlLigneColonne -Doc $Doc -Position $Position
    $Doc.Erreurs.Add(@{ Code = $Code; Message = $Message; Ligne = $lc.Ligne; Colonne = $lc.Colonne; Position = $Position })
}

function ConvertFrom-Html {
    # Analyse un texte HTML et renvoie un document : @{ Texte; Racine; Elements; Erreurs; Chemin }
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Texte, [string]$Chemin = '')
    $doc = @{
        Texte = $Texte; Chemin = $Chemin
        Racine = (New-HtmlNoeud -Type 'document' -Start 0)
        Elements = (New-Object System.Collections.Generic.List[object])
        Erreurs = (New-Object System.Collections.Generic.List[object])
        DebutsLignes = (New-Object System.Collections.Generic.List[int])
    }
    $doc.DebutsLignes.Add(0)
    for ($i = 0; $i -lt $Texte.Length; $i++) { if ($Texte[$i] -eq "`n") { $doc.DebutsLignes.Add($i + 1) } }
    $doc.Racine.End = $Texte.Length
    $pile = New-Object System.Collections.Generic.List[object]
    $pile.Add($doc.Racine)
    $pos = 0
    $n = $Texte.Length
    $ordre = 0
    while ($pos -lt $n) {
        $m = $script:RxJeton.Match($Texte, $pos)
        if (-not $m.Success -or $m.Length -eq 0) { break }
        $courant = $pile[$pile.Count - 1]
        if ($m.Groups['text'].Success) {
            $nd = New-HtmlNoeud -Type 'text' -Start $m.Index
            $nd.End = $m.Index + $m.Length; $nd.Texte = $m.Value; $nd.Parent = $courant
            $courant.Children.Add($nd)
            $pos = $nd.End
            continue
        }
        if ($m.Groups['comment'].Success -or $m.Groups['bogus'].Success) {
            $nd = New-HtmlNoeud -Type 'comment' -Start $m.Index
            $nd.End = $m.Index + $m.Length; $nd.Texte = $m.Value; $nd.Parent = $courant
            $courant.Children.Add($nd)
            $pos = $nd.End
            continue
        }
        if ($m.Groups['doctype'].Success) {
            $nd = New-HtmlNoeud -Type 'doctype' -Start $m.Index
            $nd.End = $m.Index + $m.Length; $nd.Texte = $m.Value; $nd.Parent = $courant
            $courant.Children.Add($nd)
            $pos = $nd.End
            continue
        }
        if ($m.Groups['starttag'].Success) {
            $tag = $m.Groups['tag'].Value.ToLowerInvariant()
            # Fermetures implicites
            Close-HtmlImplicite -Doc $doc -Pile $pile -Tag $tag -Position $m.Index
            $courant = $pile[$pile.Count - 1]
            $nd = New-HtmlNoeud -Type 'element' -Tag $tag -Start $m.Index
            $nd.OpenEnd = $m.Index + $m.Length
            $nd.End = $nd.OpenEnd
            $nd.Parent = $courant
            $ordre++; $nd.Ordre = $ordre
            $attrsTexte = $m.Groups['attrs'].Value
            $attrsDebut = $m.Groups['attrs'].Index
            if ($attrsTexte -match '/\s*$') { $nd.AutoFerme = $true }
            foreach ($am in $script:RxAttr.Matches($attrsTexte)) {
                $nom = $am.Groups[1].Value.ToLowerInvariant()
                if ($nom -eq '/') { continue }
                $val = ''
                $vs = -1; $ve = -1; $quote = ''
                if ($am.Groups[2].Success) { $val = $am.Groups[2].Value; $vs = $attrsDebut + $am.Groups[2].Index; $ve = $vs + $am.Groups[2].Length; $quote = '"' }
                elseif ($am.Groups[3].Success) { $val = $am.Groups[3].Value; $vs = $attrsDebut + $am.Groups[3].Index; $ve = $vs + $am.Groups[3].Length; $quote = "'" }
                elseif ($am.Groups[4].Success) { $val = $am.Groups[4].Value; $vs = $attrsDebut + $am.Groups[4].Index; $ve = $vs + $am.Groups[4].Length }
                $span = @{ Nom = $nom; Valeur = (ConvertFrom-HtmlEntites $val); Start = $attrsDebut + $am.Index; End = $attrsDebut + $am.Index + $am.Length; ValeurStart = $vs; ValeurEnd = $ve; Quote = $quote; SansValeur = (-not ($am.Groups[2].Success -or $am.Groups[3].Success -or $am.Groups[4].Success)) }
                if ($nd.Attrs.Contains($nom)) { Add-HtmlErreur -Doc $doc -Code 'attr-duplique' -Message ("Duplicate attribute " + [char]0x201C + $nom + [char]0x201D + '.') -Position $span.Start; continue }
                $nd.Attrs[$nom] = $span.Valeur
                $nd.AttrSpans.Add($span)
            }
            $courant.Children.Add($nd)
            $doc.Elements.Add($nd)
            $pos = $nd.OpenEnd
            if ($script:Vides.ContainsKey($tag)) { continue }
            if ($script:TexteBrut.ContainsKey($tag)) {
                $idx = $Texte.IndexOf('</' + $tag, $pos, [System.StringComparison]::OrdinalIgnoreCase)
                if ($idx -lt 0) { $idx = $n }
                if ($idx -gt $pos) {
                    $tn = New-HtmlNoeud -Type 'text' -Start $pos
                    $tn.End = $idx; $tn.Texte = $Texte.Substring($pos, $idx - $pos); $tn.Parent = $nd
                    $nd.Children.Add($tn)
                }
                if ($idx -lt $n) {
                    $fin = $Texte.IndexOf('>', $idx)
                    if ($fin -lt 0) { $fin = $n - 1 }
                    $nd.Close = $idx; $nd.End = $fin + 1
                    $pos = $fin + 1
                }
                else { $nd.End = $n; $nd.Implicite = $true; $pos = $n; Add-HtmlErreur -Doc $doc -Code 'non-ferme' -Message ("Unclosed element " + [char]0x201C + $tag + [char]0x201D + '.') -Position $nd.Start }
                continue
            }
            if ($nd.AutoFerme) {
                Add-HtmlErreur -Doc $doc -Code 'auto-ferme' -Message ("Self-closing syntax (" + [char]0x201C + '/>' + [char]0x201D + ") used on a non-void HTML element. Ignoring the slash and treating as a start tag.") -Position $nd.Start
            }
            $pile.Add($nd)
            continue
        }
        if ($m.Groups['endtag'].Success) {
            $tag = $m.Groups['etag'].Value.ToLowerInvariant()
            $finTag = $m.Index + $m.Length
            $pos = $finTag
            $trouve = -1
            for ($k = $pile.Count - 1; $k -ge 1; $k--) { if ($pile[$k].Tag -eq $tag) { $trouve = $k; break } }
            if ($trouve -lt 0) {
                if ($script:Vides.ContainsKey($tag)) { continue }
                Add-HtmlErreur -Doc $doc -Code 'fermante-orpheline' -Message ("Stray end tag " + [char]0x201C + $tag + [char]0x201D + '.') -Position $m.Index
                continue
            }
            $violation = $false
            for ($k = $pile.Count - 1; $k -gt $trouve; $k--) {
                $e = $pile[$k]
                $e.End = $m.Index; $e.Implicite = $true
                if (-not $script:FinOptionnelle.ContainsKey($e.Tag)) { $violation = $true }
                $pile.RemoveAt($k)
            }
            if ($violation) {
                Add-HtmlErreur -Doc $doc -Code 'imbrication' -Message ("End tag " + [char]0x201C + $tag + [char]0x201D + ' violates nesting rules.') -Position $m.Index
            }
            $e = $pile[$trouve]
            $e.Close = $m.Index; $e.End = $finTag
            $pile.RemoveAt($trouve)
            continue
        }
        $pos = $m.Index + [math]::Max(1, $m.Length)
    }
    for ($k = $pile.Count - 1; $k -ge 1; $k--) {
        $e = $pile[$k]
        $e.End = $n; $e.Implicite = $true
        if (-not $script:FinOptionnelle.ContainsKey($e.Tag)) {
            Add-HtmlErreur -Doc $doc -Code 'non-ferme' -Message ("Unclosed element " + [char]0x201C + $e.Tag + [char]0x201D + '.') -Position $e.Start
        }
    }
    return $doc
}

function Close-HtmlImplicite {
    param($Doc, $Pile, [string]$Tag, [int]$Position)
    $fermer = $null
    $arrets = @()
    if ($script:FermeP.ContainsKey($Tag)) { $fermer = @('p'); $arrets = @('button', 'table', 'td', 'th', 'li', 'div', 'section', 'article', 'header', 'footer', 'main', 'nav', 'aside', 'body', 'html', 'blockquote', 'form', 'figure') }
    if ($Tag -eq 'li') { $fermer = @('li', 'p'); $arrets = @('ul', 'ol', 'menu', 'body') }
    elseif ($Tag -eq 'dt' -or $Tag -eq 'dd') { $fermer = @('dt', 'dd', 'p'); $arrets = @('dl', 'body') }
    elseif ($Tag -eq 'tr') { $fermer = @('tr', 'td', 'th'); $arrets = @('table', 'thead', 'tbody', 'tfoot') }
    elseif ($Tag -eq 'td' -or $Tag -eq 'th') { $fermer = @('td', 'th'); $arrets = @('tr', 'table') }
    elseif ($Tag -eq 'thead' -or $Tag -eq 'tbody' -or $Tag -eq 'tfoot') { $fermer = @('thead', 'tbody', 'tfoot', 'tr', 'td', 'th', 'caption'); $arrets = @('table') }
    elseif ($Tag -eq 'option') { $fermer = @('option'); $arrets = @('select', 'datalist', 'optgroup') }
    elseif ($Tag -match '^h[1-6]$') {
        $haut = $Pile[$Pile.Count - 1]
        if ($haut.Tag -match '^h[1-6]$') {
            Add-HtmlErreur -Doc $Doc -Code 'titre-imbrique' -Message ('Heading cannot be a child of another heading.') -Position $Position
            $haut.End = $Position; $haut.Implicite = $true
            $Pile.RemoveAt($Pile.Count - 1)
        }
    }
    if ($null -eq $fermer) { return }
    for ($k = $Pile.Count - 1; $k -ge 1; $k--) {
        $e = $Pile[$k]
        if ($arrets -contains $e.Tag) { return }
        if ($fermer -contains $e.Tag) {
            for ($j = $Pile.Count - 1; $j -ge $k; $j--) {
                $x = $Pile[$j]
                $x.End = $Position; $x.Implicite = $true
                if (-not $script:FinOptionnelle.ContainsKey($x.Tag)) {
                    Add-HtmlErreur -Doc $Doc -Code 'non-ferme' -Message ("Unclosed element " + [char]0x201C + $x.Tag + [char]0x201D + '.') -Position $x.Start
                }
                $Pile.RemoveAt($j)
            }
            return
        }
    }
}

# --------------------------------------------------------------------------
# Lecture de l'arbre
# --------------------------------------------------------------------------

function Get-HtmlEnfantsElements {
    param($Noeud)
    $r = New-Object System.Collections.Generic.List[object]
    foreach ($c in $Noeud.Children) { if ($c.Type -eq 'element') { $r.Add($c) } }
    return , $r
}

function Get-HtmlTexte {
    # Texte visible (entites decodees, espaces reduits) d'un noeud.
    param($Noeud)
    if ($null -eq $Noeud) { return '' }
    $sb = New-Object System.Text.StringBuilder
    Add-HtmlTexteRec -Noeud $Noeud -Sb $sb
    $t = ConvertFrom-HtmlEntites $sb.ToString()
    return ([regex]::Replace($t, '\s+', ' ')).Trim()
}

function Add-HtmlTexteRec {
    param($Noeud, $Sb)
    if ($Noeud.Type -eq 'text') { [void]$Sb.Append($Noeud.Texte); return }
    if ($Noeud.Type -eq 'element') {
        if ($Noeud.Tag -eq 'script' -or $Noeud.Tag -eq 'style') { return }
        if ($Noeud.Tag -eq 'br') { [void]$Sb.Append(' '); return }
        if ($Noeud.Tag -eq 'img') { return }
    }
    foreach ($c in $Noeud.Children) { Add-HtmlTexteRec -Noeud $c -Sb $Sb }
    if ($Noeud.Type -eq 'element' -and $script:Blocs.ContainsKey($Noeud.Tag)) { [void]$Sb.Append(' ') }
}

function Get-HtmlAncetres {
    param($Noeud)
    $r = New-Object System.Collections.Generic.List[object]
    $p = $Noeud.Parent
    while ($null -ne $p -and $p.Type -eq 'element') { $r.Add($p); $p = $p.Parent }
    return , $r
}

function Get-HtmlClasses {
    param($Noeud)
    if ($null -eq $Noeud -or -not $Noeud.Attrs.Contains('class')) { return @() }
    return @($Noeud.Attrs['class'] -split '\s+' | Where-Object { $_ -ne '' })
}

function Get-HtmlParentCommun {
    param([object[]]$Noeuds)
    if ($Noeuds.Count -eq 0) { return $null }
    $chaine = New-Object System.Collections.Generic.List[object]
    $p = $Noeuds[0].Parent
    while ($null -ne $p) { $chaine.Add($p); $p = $p.Parent }
    foreach ($cand in $chaine) {
        $ok = $true
        foreach ($nd in $Noeuds) {
            $x = $nd.Parent; $trouve = $false
            while ($null -ne $x) { if ([object]::ReferenceEquals($x, $cand)) { $trouve = $true; break }; $x = $x.Parent }
            if (-not $trouve) { $ok = $false; break }
        }
        if ($ok) { return $cand }
    }
    return $null
}

function Get-HtmlEnfantDirectVers {
    # Renvoie l'enfant direct de $Parent qui contient $Noeud (ou $Noeud lui-meme).
    param($Parent, $Noeud)
    $x = $Noeud
    while ($null -ne $x -and -not [object]::ReferenceEquals($x.Parent, $Parent)) { $x = $x.Parent }
    return $x
}

function Get-HtmlIndexElement {
    param($Noeud)
    $i = 0
    foreach ($c in $Noeud.Parent.Children) {
        if ($c.Type -ne 'element') { continue }
        if ([object]::ReferenceEquals($c, $Noeud)) { return $i }
        $i++
    }
    return -1
}

function Get-HtmlBalise {
    # Texte source de la balise ouvrante.
    param($Doc, $Noeud)
    return $Doc.Texte.Substring($Noeud.Start, $Noeud.OpenEnd - $Noeud.Start)
}

function Get-HtmlSource {
    param($Doc, $Noeud)
    return $Doc.Texte.Substring($Noeud.Start, $Noeud.End - $Noeud.Start)
}

function Get-HtmlDescription {
    # Description courte d'un element pour les journaux : tag#id.classe "texte..."
    param($Noeud)
    if ($null -eq $Noeud) { return '(aucun)' }
    $d = '<' + $Noeud.Tag
    if ($Noeud.Attrs.Contains('id')) { $d += '#' + $Noeud.Attrs['id'] }
    foreach ($c in (Get-HtmlClasses $Noeud)) { $d += '.' + $c }
    $d += '>'
    $t = Get-HtmlTexte $Noeud
    if ($t.Length -gt 40) { $t = $t.Substring(0, 40) + '...' }
    if ($t) { $d += ' "' + $t + '"' }
    elseif ($Noeud.Attrs.Contains('src')) { $d += ' src=' + $Noeud.Attrs['src'] }
    return $d
}

# --------------------------------------------------------------------------
# Selecteurs CSS
# --------------------------------------------------------------------------

function ConvertFrom-Selecteur {
    # Renvoie une liste de selecteurs complexes. Chaque complexe = liste d'etapes @{ Comb; Comp }
    # Comb : combinateur AVANT ce compose ('' pour le premier, ' ', '>', '+', '~').
    param([Parameter(Mandatory)][string]$Selecteur)
    $liste = New-Object System.Collections.Generic.List[object]
    foreach ($partie in (Split-SelecteurListe $Selecteur)) {
        $p = $partie.Trim()
        if ($p -eq '') { continue }
        $etapes = New-Object System.Collections.Generic.List[object]
        $i = 0; $len = $p.Length; $comb = ''
        while ($i -lt $len) {
            $c = $p[$i]
            if ($c -eq ' ' -or $c -eq "`t" -or $c -eq "`n" -or $c -eq "`r") {
                if ($etapes.Count -gt 0 -and $comb -eq '') { $comb = ' ' }
                $i++; continue
            }
            if ($c -eq '>' -or $c -eq '+' -or $c -eq '~') { $comb = [string]$c; $i++; continue }
            $res = Read-SelecteurCompose -Texte $p -Index $i
            $etapes.Add(@{ Comb = $(if ($etapes.Count -eq 0) { '' } else { $comb }); Comp = $res.Comp })
            $comb = ''
            $i = $res.Index
        }
        if ($etapes.Count -gt 0) { $liste.Add($etapes) }
    }
    return , $liste
}

function Split-SelecteurListe {
    param([string]$Selecteur)
    $r = New-Object System.Collections.Generic.List[string]
    $prof = 0; $deb = 0; $q = $null
    for ($i = 0; $i -lt $Selecteur.Length; $i++) {
        $c = $Selecteur[$i]
        if ($q) { if ($c -eq $q) { $q = $null }; continue }
        if ($c -eq '"' -or $c -eq "'") { $q = $c; continue }
        if ($c -eq '(' -or $c -eq '[') { $prof++ }
        elseif ($c -eq ')' -or $c -eq ']') { $prof-- }
        elseif ($c -eq ',' -and $prof -eq 0) { $r.Add($Selecteur.Substring($deb, $i - $deb)); $deb = $i + 1 }
    }
    $r.Add($Selecteur.Substring($deb))
    return , $r
}

function Read-SelecteurCompose {
    param([string]$Texte, [int]$Index)
    $comp = @{ Tag = $null; Id = $null; Classes = (New-Object System.Collections.Generic.List[string]); Attrs = (New-Object System.Collections.Generic.List[object]); Pseudos = (New-Object System.Collections.Generic.List[object]) }
    $i = $Index; $len = $Texte.Length
    $rxIdent = '\G-?[_a-zA-Z0-9À-￿\\-][_a-zA-Z0-9À-￿\\-]*'
    while ($i -lt $len) {
        $c = $Texte[$i]
        if ($c -eq '*') { $comp.Tag = '*'; $i++; continue }
        if ($c -eq '.') {
            $m = [regex]::Match($Texte.Substring($i + 1), '^-?[_a-zA-Z0-9À-￿-]+')
            $comp.Classes.Add($m.Value); $i += 1 + $m.Length; continue
        }
        if ($c -eq '#') {
            $m = [regex]::Match($Texte.Substring($i + 1), '^-?[_a-zA-Z0-9À-￿-]+')
            $comp.Id = $m.Value; $i += 1 + $m.Length; continue
        }
        if ($c -eq '[') {
            $fin = $Texte.IndexOf(']', $i)
            if ($fin -lt 0) { $fin = $len - 1 }
            $contenu = $Texte.Substring($i + 1, $fin - $i - 1)
            $m = [regex]::Match($contenu, '^\s*([^\s~|^$*=]+)\s*(?:([~|^$*]?=)\s*(?:"([^"]*)"|''([^'']*)''|([^\s\]]+))\s*(i)?)?\s*$')
            if ($m.Success) {
                $v = $null
                if ($m.Groups[3].Success) { $v = $m.Groups[3].Value } elseif ($m.Groups[4].Success) { $v = $m.Groups[4].Value } elseif ($m.Groups[5].Success) { $v = $m.Groups[5].Value }
                $comp.Attrs.Add(@{ Nom = $m.Groups[1].Value.ToLowerInvariant(); Op = $m.Groups[2].Value; Valeur = $v })
            }
            $i = $fin + 1; continue
        }
        if ($c -eq ':') {
            $elem = $false
            if ($i + 1 -lt $len -and $Texte[$i + 1] -eq ':') { $elem = $true; $i++ }
            $m = [regex]::Match($Texte.Substring($i + 1), '^-?[_a-zA-Z0-9-]+')
            $nom = $m.Value.ToLowerInvariant()
            $i += 1 + $m.Length
            $arg = $null
            if ($i -lt $len -and $Texte[$i] -eq '(') {
                $prof = 1; $j = $i + 1
                while ($j -lt $len -and $prof -gt 0) { if ($Texte[$j] -eq '(') { $prof++ } elseif ($Texte[$j] -eq ')') { $prof-- }; $j++ }
                $arg = $Texte.Substring($i + 1, $j - $i - 2)
                $i = $j
            }
            if ($nom -in @('before', 'after', 'first-line', 'first-letter', 'marker', 'placeholder', 'selection')) { $elem = $true }
            $comp.Pseudos.Add(@{ Nom = $nom; Arg = $arg; Element = $elem })
            continue
        }
        $m = [regex]::Match($Texte.Substring($i), '^-?[_a-zA-Z][_a-zA-Z0-9-]*')
        if ($m.Success -and $m.Length -gt 0 -and $null -eq $comp.Tag) { $comp.Tag = $m.Value.ToLowerInvariant(); $i += $m.Length; continue }
        break
    }
    return @{ Comp = $comp; Index = $i }
}

function Get-Specificite {
    # Renvoie un tableau @(a, b, c) pour un selecteur simple (pas une liste).
    param([string]$Selecteur)
    $a = 0; $b = 0; $c = 0
    $liste = ConvertFrom-Selecteur $Selecteur
    if ($liste.Count -eq 0) { return @(0, 0, 0) }
    foreach ($et in $liste[0]) {
        $comp = $et.Comp
        if ($comp.Id) { $a++ }
        $b += $comp.Classes.Count + $comp.Attrs.Count
        if ($comp.Tag -and $comp.Tag -ne '*') { $c++ }
        foreach ($ps in $comp.Pseudos) {
            if ($ps.Element) { $c++ }
            elseif ($ps.Nom -eq 'not' -or $ps.Nom -eq 'is') {
                if ($ps.Arg) { $s = Get-Specificite $ps.Arg; $a += $s[0]; $b += $s[1]; $c += $s[2] }
            }
            elseif ($ps.Nom -eq 'where') { }
            else { $b++ }
        }
    }
    return @($a, $b, $c)
}

function Test-HtmlCompose {
    param($Noeud, $Comp)
    if ($Noeud.Type -ne 'element') { return $false }
    if ($Comp.Tag -and $Comp.Tag -ne '*' -and $Comp.Tag -ne $Noeud.Tag) { return $false }
    if ($Comp.Id -and (-not $Noeud.Attrs.Contains('id') -or $Noeud.Attrs['id'] -ne $Comp.Id)) { return $false }
    if ($Comp.Classes.Count -gt 0) {
        $cl = Get-HtmlClasses $Noeud
        foreach ($k in $Comp.Classes) { if ($cl -notcontains $k) { return $false } }
    }
    foreach ($at in $Comp.Attrs) {
        if (-not $Noeud.Attrs.Contains($at.Nom)) { return $false }
        if ($at.Op) {
            $v = [string]$Noeud.Attrs[$at.Nom]; $w = [string]$at.Valeur
            switch ($at.Op) {
                '=' { if ($v -ne $w) { return $false } }
                '~=' { if (($v -split '\s+') -notcontains $w) { return $false } }
                '^=' { if (-not $v.StartsWith($w)) { return $false } }
                '$=' { if (-not $v.EndsWith($w)) { return $false } }
                '*=' { if ($v.IndexOf($w) -lt 0) { return $false } }
                '|=' { if ($v -ne $w -and -not $v.StartsWith($w + '-')) { return $false } }
            }
        }
    }
    foreach ($ps in $Comp.Pseudos) {
        if ($ps.Element) { continue }
        switch ($ps.Nom) {
            'first-child' { if ((Get-HtmlIndexElement $Noeud) -ne 0) { return $false } }
            'last-child' { $fr = Get-HtmlEnfantsElements $Noeud.Parent; if (-not [object]::ReferenceEquals($fr[$fr.Count - 1], $Noeud)) { return $false } }
            'only-child' { $fr = Get-HtmlEnfantsElements $Noeud.Parent; if ($fr.Count -ne 1) { return $false } }
            'first-of-type' { foreach ($f in (Get-HtmlEnfantsElements $Noeud.Parent)) { if ($f.Tag -eq $Noeud.Tag) { if (-not [object]::ReferenceEquals($f, $Noeud)) { return $false }; break } } }
            'last-of-type' { $der = $null; foreach ($f in (Get-HtmlEnfantsElements $Noeud.Parent)) { if ($f.Tag -eq $Noeud.Tag) { $der = $f } }; if (-not [object]::ReferenceEquals($der, $Noeud)) { return $false } }
            'nth-child' { if (-not (Test-HtmlNieme -Index ((Get-HtmlIndexElement $Noeud) + 1) -Formule $ps.Arg)) { return $false } }
            'nth-last-child' { $fr = Get-HtmlEnfantsElements $Noeud.Parent; if (-not (Test-HtmlNieme -Index ($fr.Count - (Get-HtmlIndexElement $Noeud)) -Formule $ps.Arg)) { return $false } }
            'nth-of-type' {
                $k = 0; foreach ($f in (Get-HtmlEnfantsElements $Noeud.Parent)) { if ($f.Tag -eq $Noeud.Tag) { $k++; if ([object]::ReferenceEquals($f, $Noeud)) { break } } }
                if (-not (Test-HtmlNieme -Index $k -Formule $ps.Arg)) { return $false }
            }
            'not' { if ($ps.Arg -and (Test-HtmlSelecteur -Noeud $Noeud -Selecteur $ps.Arg)) { return $false } }
            'is' { if ($ps.Arg -and -not (Test-HtmlSelecteur -Noeud $Noeud -Selecteur $ps.Arg)) { return $false } }
            'where' { if ($ps.Arg -and -not (Test-HtmlSelecteur -Noeud $Noeud -Selecteur $ps.Arg)) { return $false } }
            'root' { if ($Noeud.Tag -ne 'html') { return $false } }
            'empty' { foreach ($ch in $Noeud.Children) { if ($ch.Type -eq 'element' -or ($ch.Type -eq 'text' -and $ch.Texte.Trim() -ne '')) { return $false } } }
            'link' { if (-not ($Noeud.Tag -eq 'a' -and $Noeud.Attrs.Contains('href'))) { return $false } }
            'checked' { if (-not $Noeud.Attrs.Contains('checked') -and -not $Noeud.Attrs.Contains('selected')) { return $false } }
            'disabled' { if (-not $Noeud.Attrs.Contains('disabled')) { return $false } }
            default { }
        }
    }
    return $true
}

function Test-HtmlNieme {
    param([int]$Index, [string]$Formule)
    $f = ($Formule -replace '\s', '').ToLowerInvariant()
    if ($f -eq 'odd') { return ($Index % 2) -eq 1 }
    if ($f -eq 'even') { return ($Index % 2) -eq 0 }
    $m = [regex]::Match($f, '^([+-]?\d*)n([+-]\d+)?$')
    if ($m.Success) {
        $a = 1
        if ($m.Groups[1].Value -eq '-') { $a = -1 } elseif ($m.Groups[1].Value -ne '' -and $m.Groups[1].Value -ne '+') { $a = [int]$m.Groups[1].Value }
        $b = 0; if ($m.Groups[2].Success) { $b = [int]$m.Groups[2].Value }
        if ($a -eq 0) { return $Index -eq $b }
        $q = ($Index - $b) / $a
        return ($q -ge 0 -and [math]::Floor($q) -eq $q)
    }
    $n = 0
    if ([int]::TryParse($f, [ref]$n)) { return $Index -eq $n }
    return $false
}

function Test-HtmlSelecteur {
    param($Noeud, [string]$Selecteur, $Analyse = $null)
    if ($null -eq $Analyse) { $Analyse = ConvertFrom-Selecteur $Selecteur }
    foreach ($complexe in $Analyse) {
        if (Test-HtmlComplexe -Noeud $Noeud -Etapes $complexe -Index ($complexe.Count - 1)) { return $true }
    }
    return $false
}

function Test-HtmlComplexe {
    param($Noeud, $Etapes, [int]$Index)
    if (-not (Test-HtmlCompose -Noeud $Noeud -Comp $Etapes[$Index].Comp)) { return $false }
    if ($Index -eq 0) { return $true }
    $comb = $Etapes[$Index].Comb
    switch ($comb) {
        '>' {
            $p = $Noeud.Parent
            if ($null -eq $p -or $p.Type -ne 'element') { return $false }
            return (Test-HtmlComplexe -Noeud $p -Etapes $Etapes -Index ($Index - 1))
        }
        '+' {
            $prec = Get-HtmlFrerePrecedent $Noeud
            if ($null -eq $prec) { return $false }
            return (Test-HtmlComplexe -Noeud $prec -Etapes $Etapes -Index ($Index - 1))
        }
        '~' {
            $prec = Get-HtmlFrerePrecedent $Noeud
            while ($null -ne $prec) {
                if (Test-HtmlComplexe -Noeud $prec -Etapes $Etapes -Index ($Index - 1)) { return $true }
                $prec = Get-HtmlFrerePrecedent $prec
            }
            return $false
        }
        default {
            $p = $Noeud.Parent
            while ($null -ne $p -and $p.Type -eq 'element') {
                if (Test-HtmlComplexe -Noeud $p -Etapes $Etapes -Index ($Index - 1)) { return $true }
                $p = $p.Parent
            }
            return $false
        }
    }
}

function Get-HtmlFrerePrecedent {
    param($Noeud)
    $prec = $null
    foreach ($c in $Noeud.Parent.Children) {
        if ([object]::ReferenceEquals($c, $Noeud)) { return $prec }
        if ($c.Type -eq 'element') { $prec = $c }
    }
    return $null
}

function Get-HtmlFrereSuivant {
    param($Noeud)
    $vu = $false
    foreach ($c in $Noeud.Parent.Children) {
        if ($vu -and $c.Type -eq 'element') { return $c }
        if ([object]::ReferenceEquals($c, $Noeud)) { $vu = $true }
    }
    return $null
}

function Select-Html {
    # Renvoie les elements du document qui correspondent au selecteur.
    param([Parameter(Mandatory)]$Doc, [Parameter(Mandatory)][string]$Selecteur, $Dans = $null)
    $res = New-Object System.Collections.Generic.List[object]
    $an = $null
    try { $an = ConvertFrom-Selecteur $Selecteur } catch { return , $res }
    foreach ($e in $Doc.Elements) {
        if ($null -ne $Dans) {
            $x = $e.Parent; $dedans = $false
            while ($null -ne $x) { if ([object]::ReferenceEquals($x, $Dans)) { $dedans = $true; break }; $x = $x.Parent }
            if (-not $dedans) { continue }
        }
        if (Test-HtmlSelecteur -Noeud $e -Selecteur $Selecteur -Analyse $an) { $res.Add($e) }
    }
    return , $res
}

# --------------------------------------------------------------------------
# Edition par remplacements (splices)
# --------------------------------------------------------------------------

function New-Remplacement {
    param([int]$Debut, [int]$Fin, [AllowEmptyString()][string]$Texte)
    return @{ Debut = $Debut; Fin = $Fin; Texte = $Texte }
}

function Invoke-Remplacements {
    # Applique des remplacements (tries par position decroissante). Refuse les chevauchements.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Texte, [Parameter(Mandatory)]$Remplacements)
    $tries = @($Remplacements | Sort-Object -Property @{ Expression = { $_.Debut }; Descending = $true }, @{ Expression = { $_.Fin }; Descending = $true })
    $sb = New-Object System.Text.StringBuilder($Texte)
    $limite = [int]::MaxValue
    foreach ($r in $tries) {
        if ($r.Fin -gt $limite) { throw "Remplacements qui se chevauchent ($($r.Debut)-$($r.Fin))" }
        [void]$sb.Remove($r.Debut, $r.Fin - $r.Debut)
        [void]$sb.Insert($r.Debut, $r.Texte)
        $limite = $r.Debut
    }
    return $sb.ToString()
}

function Get-DebutLigne {
    param([string]$Texte, [int]$Position)
    if ($Position -le 0) { return 0 }
    $i = $Texte.LastIndexOf("`n", [math]::Max(0, $Position - 1))
    if ($i -lt 0) { return 0 }
    return $i + 1
}

function Get-FinLigne {
    # Position du caractere de fin de ligne (\r ou \n) ou fin du texte.
    param([string]$Texte, [int]$Position)
    $i = $Texte.IndexOf("`n", $Position)
    if ($i -lt 0) { return $Texte.Length }
    if ($i -gt 0 -and $Texte[$i - 1] -eq "`r") { return $i - 1 }
    return $i
}

function Get-IndentAvant {
    # Indentation de la ligne si $Position n'est precede que d'espaces sur sa ligne, sinon $null.
    param([string]$Texte, [int]$Position)
    $d = Get-DebutLigne -Texte $Texte -Position $Position
    $avant = $Texte.Substring($d, $Position - $d)
    if ($avant -match '^[ \t]*$') { return $avant }
    return $null
}

function Get-IndentLigne {
    param([string]$Texte, [int]$Position)
    $d = Get-DebutLigne -Texte $Texte -Position $Position
    $m = [regex]::Match($Texte.Substring($d), '^[ \t]*')
    return $m.Value
}

function Get-UniteIndent {
    param([string]$Texte)
    $tabs = ([regex]::Matches($Texte, '(?m)^\t+\S')).Count
    $espaces = [regex]::Matches($Texte, '(?m)^( +)\S')
    if ($tabs -gt $espaces.Count) { return "`t" }
    $compte = @{}
    foreach ($m in $espaces) { $l = $m.Groups[1].Value.Length; if ($l -le 8) { if ($compte.ContainsKey($l)) { $compte[$l]++ } else { $compte[$l] = 1 } } }
    foreach ($k in 2, 4, 3, 8) { if ($compte.ContainsKey($k)) { return (' ' * $k) } }
    return '    '
}

function Get-FinDeLigne {
    param([string]$Texte)
    if ($Texte.IndexOf("`r`n") -ge 0) { return "`r`n" }
    return "`n"
}

function Test-SeulSurSesLignes {
    param([string]$Texte, [int]$Debut, [int]$Fin)
    $ind = Get-IndentAvant -Texte $Texte -Position $Debut
    if ($null -eq $ind) { return $false }
    $fl = Get-FinLigne -Texte $Texte -Position $Fin
    return ($Texte.Substring($Fin, $fl - $Fin).Trim() -eq '')
}

function Add-IndentBloc {
    param([string]$Bloc, [string]$Unite, [string]$Nl)
    $lignes = $Bloc -split "\r?\n"
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lignes) { if ($l.Trim() -eq '') { $r.Add('') } else { $r.Add($Unite + $l) } }
    return ($r -join $Nl)
}

function Set-IndentFragment {
    # Reindente un fragment (lignes) : retire l'indentation commune puis prefixe par $Indent.
    param([string]$Fragment, [string]$Indent, [string]$Nl)
    $lignes = @($Fragment.Trim("`r", "`n") -split "\r?\n")
    $min = [int]::MaxValue
    foreach ($l in $lignes) {
        if ($l.Trim() -eq '') { continue }
        $m = [regex]::Match($l, '^[ \t]*').Value.Length
        if ($m -lt $min) { $min = $m }
    }
    if ($min -eq [int]::MaxValue) { $min = 0 }
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lignes) {
        if ($l.Trim() -eq '') { $r.Add(''); continue }
        $r.Add($Indent + $l.Substring([math]::Min($min, $l.Length)))
    }
    return ($r -join $Nl)
}

function New-RemplacementAttribut {
    # Ajoute ou remplace un attribut dans la balise ouvrante d'un element.
    param($Doc, $Noeud, [string]$Nom, [string]$Valeur, [switch]$AjouterClasse)
    $Nom = $Nom.ToLowerInvariant()
    foreach ($sp in $Noeud.AttrSpans) {
        if ($sp.Nom -ne $Nom) { continue }
        $nouvelle = $Valeur
        if ($AjouterClasse) {
            $cl = @($sp.Valeur -split '\s+' | Where-Object { $_ -ne '' })
            if ($cl -contains $Valeur) { return $null }
            $nouvelle = (@($cl) + $Valeur) -join ' '
        }
        $txt = $Nom + '="' + (ConvertTo-HtmlEchappe $nouvelle -Attribut) + '"'
        return (New-Remplacement -Debut $sp.Start -Fin $sp.End -Texte $txt)
    }
    $balise = Get-HtmlBalise -Doc $Doc -Noeud $Noeud
    $pos = $Noeud.OpenEnd - 1
    $m = [regex]::Match($balise, '\s*/?\s*>$')
    if ($m.Success) { $pos = $Noeud.Start + $m.Index }
    return (New-Remplacement -Debut $pos -Fin $pos -Texte (' ' + $Nom + '="' + (ConvertTo-HtmlEchappe $Valeur -Attribut) + '"'))
}

function New-RemplacementSupprAttribut {
    param($Doc, $Noeud, [string]$Nom, [string]$Classe)
    foreach ($sp in $Noeud.AttrSpans) {
        if ($sp.Nom -ne $Nom.ToLowerInvariant()) { continue }
        if ($Classe) {
            $cl = @($sp.Valeur -split '\s+' | Where-Object { $_ -ne '' -and $_ -ne $Classe })
            if ($cl.Count -gt 0) { return (New-Remplacement -Debut $sp.Start -Fin $sp.End -Texte ('class="' + ($cl -join ' ') + '"')) }
        }
        $deb = $sp.Start
        while ($deb -gt 0 -and ($Doc.Texte[$deb - 1] -eq ' ' -or $Doc.Texte[$deb - 1] -eq "`t")) { $deb-- }
        return (New-Remplacement -Debut $deb -Fin $sp.End -Texte '')
    }
    return $null
}

function New-RemplacementEnvelopper {
    # Entoure les noeuds freres contigus $Premier..$Dernier par $Ouvrante / $Fermante.
    param($Doc, $Premier, $Dernier, [string]$Ouvrante, [string]$Fermante)
    $t = $Doc.Texte
    $nl = Get-FinDeLigne $t
    $unite = Get-UniteIndent $t
    $indent = Get-IndentAvant -Texte $t -Position $Premier.Start
    $finL = Get-FinLigne -Texte $t -Position $Dernier.End
    $resteFin = $t.Substring($Dernier.End, $finL - $Dernier.End)
    if ($null -ne $indent -and $resteFin.Trim() -eq '') {
        $deb = Get-DebutLigne -Texte $t -Position $Premier.Start
        $bloc = $t.Substring($deb, $finL - $deb)
        $nouveau = $indent + $Ouvrante + $nl + (Add-IndentBloc -Bloc $bloc -Unite $unite -Nl $nl) + $nl + $indent + $Fermante
        return (New-Remplacement -Debut $deb -Fin $finL -Texte $nouveau)
    }
    $contenu = $t.Substring($Premier.Start, $Dernier.End - $Premier.Start)
    return (New-Remplacement -Debut $Premier.Start -Fin $Dernier.End -Texte ($Ouvrante + $contenu + $Fermante))
}

function New-RemplacementInsererDans {
    # Insere un fragment comme dernier (ou premier) enfant d'un element, avec l'indentation.
    param($Doc, $Parent, [string]$Fragment, [switch]$AuDebut)
    $t = $Doc.Texte
    $nl = Get-FinDeLigne $t
    $unite = Get-UniteIndent $t
    $indentParent = Get-IndentLigne -Texte $t -Position $Parent.Start
    $indent = $indentParent + $unite
    $frag = Set-IndentFragment -Fragment $Fragment -Indent $indent -Nl $nl
    if ($AuDebut) {
        return (New-Remplacement -Debut $Parent.OpenEnd -Fin $Parent.OpenEnd -Texte ($nl + $frag))
    }
    if ($Parent.Close -ge 0) {
        $indFerm = Get-IndentAvant -Texte $t -Position $Parent.Close
        if ($null -ne $indFerm) {
            $deb = Get-DebutLigne -Texte $t -Position $Parent.Close
            return (New-Remplacement -Debut $deb -Fin $deb -Texte ($frag + $nl))
        }
        return (New-Remplacement -Debut $Parent.Close -Fin $Parent.Close -Texte ($nl + $frag + $nl + $indentParent))
    }
    return (New-Remplacement -Debut $Parent.End -Fin $Parent.End -Texte ($nl + $frag))
}

function New-RemplacementInsererApres {
    param($Doc, $Noeud, [string]$Fragment, [switch]$Avant)
    $t = $Doc.Texte
    $nl = Get-FinDeLigne $t
    $indent = Get-IndentLigne -Texte $t -Position $Noeud.Start
    $frag = Set-IndentFragment -Fragment $Fragment -Indent $indent -Nl $nl
    if ($Avant) {
        $ind = Get-IndentAvant -Texte $t -Position $Noeud.Start
        if ($null -ne $ind) {
            $deb = Get-DebutLigne -Texte $t -Position $Noeud.Start
            return (New-Remplacement -Debut $deb -Fin $deb -Texte ($frag + $nl))
        }
        return (New-Remplacement -Debut $Noeud.Start -Fin $Noeud.Start -Texte ($frag.TrimStart() + ' '))
    }
    $fin = $Noeud.End
    $finL = Get-FinLigne -Texte $t -Position $fin
    if ($t.Substring($fin, $finL - $fin).Trim() -eq '') {
        return (New-Remplacement -Debut $finL -Fin $finL -Texte ($nl + $frag))
    }
    return (New-Remplacement -Debut $fin -Fin $fin -Texte (' ' + $frag.TrimStart()))
}

function New-RemplacementSupprimer {
    param($Doc, $Noeud)
    $t = $Doc.Texte
    if (Test-SeulSurSesLignes -Texte $t -Debut $Noeud.Start -Fin $Noeud.End) {
        $deb = Get-DebutLigne -Texte $t -Position $Noeud.Start
        $fin = $t.IndexOf("`n", $Noeud.End)
        if ($fin -lt 0) { $fin = $t.Length } else { $fin++ }
        return (New-Remplacement -Debut $deb -Fin $fin -Texte '')
    }
    return (New-Remplacement -Debut $Noeud.Start -Fin $Noeud.End -Texte '')
}

function New-RemplacementRenommer {
    param($Doc, $Noeud, [string]$NouveauTag)
    $r = New-Object System.Collections.Generic.List[object]
    $r.Add((New-Remplacement -Debut ($Noeud.Start + 1) -Fin ($Noeud.Start + 1 + $Noeud.Tag.Length) -Texte $NouveauTag))
    if ($Noeud.Close -ge 0) { $r.Add((New-Remplacement -Debut ($Noeud.Close + 2) -Fin ($Noeud.Close + 2 + $Noeud.Tag.Length) -Texte $NouveauTag)) }
    return , $r
}

function Remove-HtmlMarqueurs {
    # Retire les attributs temporaires data-shadowtp-* laisses par les editions.
    param([string]$Texte)
    return [regex]::Replace($Texte, '\s+data-shadowtp-[a-z0-9-]+="[^"]*"', '')
}

Export-ModuleMember -Function *
