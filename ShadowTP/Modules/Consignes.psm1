# ShadowTP - Consignes.psm1
# Extraction des consignes d'une page de TP (HTML enregistre, export de l'extension,
# presse-papiers HTML ou texte brut) vers un document structure :
#   @{ Titre; Numero; Url; Unites = [ @{ Id; Type; Titre; Mission; Blocs } ] }
# Types de blocs : para, code, table, liste, image, encadre.

function Get-HtmlTexteBrut {
    # Texte d'un noeud sans reduction des espaces (pour les blocs de code).
    param($Noeud)
    $sb = New-Object System.Text.StringBuilder
    Add-TexteBrutRec -Noeud $Noeud -Sb $sb
    return (ConvertFrom-HtmlEntites $sb.ToString())
}

function Add-TexteBrutRec {
    param($Noeud, $Sb)
    if ($Noeud.Type -eq 'text') { [void]$Sb.Append($Noeud.Texte); return }
    if ($Noeud.Type -eq 'element' -and $Noeud.Tag -eq 'br') { [void]$Sb.Append("`n"); return }
    foreach ($c in $Noeud.Children) { Add-TexteBrutRec -Noeud $c -Sb $Sb }
}

function Get-TexteEnLigne {
    # Texte d'un element "en ligne" : le code en ligne est entoure de `, les images ignorees.
    param($Noeud, [switch]$AvecImagesAlt)
    $sb = New-Object System.Text.StringBuilder
    Add-TexteEnLigneRec -Noeud $Noeud -Sb $sb -AvecImagesAlt:$AvecImagesAlt
    $t = ConvertFrom-HtmlEntites $sb.ToString()
    $t = $t.Replace([string][char]0x200B, '')
    return ([regex]::Replace($t, '\s+', ' ')).Trim()
}

function Add-TexteEnLigneRec {
    param($Noeud, $Sb, [switch]$AvecImagesAlt)
    if ($Noeud.Type -eq 'text') { [void]$Sb.Append($Noeud.Texte); return }
    if ($Noeud.Type -ne 'element' -and $Noeud.Type -ne 'document') { return }
    if ($Noeud.Type -eq 'element') {
        switch ($Noeud.Tag) {
            'code' { [void]$Sb.Append('`' + (Get-HtmlTexteBrut $Noeud).Replace('`', "'") + '`'); return }
            'br' { [void]$Sb.Append(' '); return }
            'img' { if ($AvecImagesAlt -and $Noeud.Attrs.Contains('alt')) { [void]$Sb.Append(' [image : ' + $Noeud.Attrs['alt'] + '] ') }; return }
            'script' { return }
            'style' { return }
            'button' { return }
            'svg' { return }
        }
        if ($Noeud.Tag -eq 'a') {
            $cl = Get-HtmlClasses $Noeud
            if ($cl -contains 'header-anchor') { return }
        }
        if ($Noeud.Tag -eq 'span') {
            $cl = Get-HtmlClasses $Noeud
            if ($cl -contains 'lang' -or $cl -contains 'line-number') { return }
        }
    }
    foreach ($c in $Noeud.Children) { Add-TexteEnLigneRec -Noeud $c -Sb $Sb -AvecImagesAlt:$AvecImagesAlt }
    if ($Noeud.Type -eq 'element' -and ($Noeud.Tag -eq 'p' -or $Noeud.Tag -eq 'li' -or $Noeud.Tag -eq 'div' -or $Noeud.Tag -match '^h\d$')) { [void]$Sb.Append(' ') }
}

function Get-CodesEnLigne {
    param([string]$Texte)
    $r = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($Texte, '`([^`]*)`')) { $r.Add($m.Groups[1].Value) }
    return , $r
}

function New-Bloc {
    param([string]$Type, [hashtable]$Props)
    $b = @{ Type = $Type }
    foreach ($k in $Props.Keys) { $b[$k] = $Props[$k] }
    return $b
}

function Get-BlocsDepuisNoeud {
    # Parcourt les enfants d'un conteneur et produit une liste de blocs (titres inclus).
    param($Noeud, $Sortie)
    foreach ($c in $Noeud.Children) {
        if ($c.Type -eq 'text') {
            $t = (ConvertFrom-HtmlEntites $c.Texte).Trim()
            if ($t) { $Sortie.Add((New-Bloc 'para' @{ Texte = $t; Codes = (Get-CodesEnLigne $t) })) }
            continue
        }
        if ($c.Type -ne 'element') { continue }
        $tag = $c.Tag
        $cl = Get-HtmlClasses $c
        if ($tag -match '^h([1-6])$') {
            $Sortie.Add((New-Bloc 'titre' @{ Niveau = [int]$Matches[1]; Texte = (Get-TexteEnLigne $c).Trim() }))
            continue
        }
        if ($tag -eq 'p') {
            $imgs = Select-Html -Doc @{ Elements = (Get-HtmlDescendants $c) } -Selecteur 'img'
            $t = Get-TexteEnLigne $c
            if ($cl -contains 'custom-block-title') { $Sortie.Add((New-Bloc 'titre-encadre' @{ Texte = $t })); continue }
            if ($t) { $Sortie.Add((New-Bloc 'para' @{ Texte = $t; Codes = (Get-CodesEnLigne $t) })) }
            foreach ($im in $imgs) { $Sortie.Add((New-Bloc 'image' @{ Src = [string]$im.Attrs['src']; Alt = [string]$im.Attrs['alt'] })) }
            continue
        }
        if ($tag -eq 'img') { $Sortie.Add((New-Bloc 'image' @{ Src = [string]$c.Attrs['src']; Alt = [string]$c.Attrs['alt'] })); continue }
        if ($tag -eq 'pre') {
            $code = Get-HtmlTexteBrut $c
            $lang = ''
            foreach ($k in (Get-HtmlClasses $c)) { if ($k -match '^language-(.+)$') { $lang = $Matches[1] } }
            $Sortie.Add((New-Bloc 'code' @{ Lang = $lang; Code = $code.TrimEnd() }))
            continue
        }
        if ($tag -eq 'div' -and (@($cl | Where-Object { $_ -match '^language-' }).Count -gt 0)) {
            $lang = ''
            foreach ($k in $cl) { if ($k -match '^language-(.+)$') { $lang = $Matches[1] } }
            $pre = $null
            foreach ($d in (Get-HtmlDescendants $c)) { if ($d.Tag -eq 'pre') { $pre = $d; break } }
            $code = ''
            if ($null -ne $pre) {
                $codeEl = $null
                foreach ($d in (Get-HtmlDescendants $pre)) { if ($d.Tag -eq 'code') { $codeEl = $d; break } }
                if ($null -eq $codeEl) { $codeEl = $pre }
                $code = Get-HtmlTexteBrut $codeEl
            }
            $Sortie.Add((New-Bloc 'code' @{ Lang = $lang; Code = $code.TrimEnd() }))
            continue
        }
        if ($tag -eq 'table') { $Sortie.Add((ConvertTo-BlocTable $c)); continue }
        if ($tag -eq 'ul' -or $tag -eq 'ol') {
            $items = New-Object System.Collections.Generic.List[object]
            foreach ($li in (Get-HtmlEnfantsElements $c)) {
                if ($li.Tag -ne 'li') { continue }
                $sous = New-Object System.Collections.Generic.List[object]
                Get-BlocsDepuisNoeud -Noeud $li -Sortie $sous
                $texte = Get-TexteEnLigne $li
                $items.Add(@{ Texte = $texte; Blocs = $sous })
            }
            $Sortie.Add((New-Bloc 'liste' @{ Ordonnee = ($tag -eq 'ol'); Items = $items }))
            continue
        }
        if ($tag -eq 'details') {
            $titre = ''
            $sous = New-Object System.Collections.Generic.List[object]
            foreach ($e in $c.Children) {
                if ($e.Type -eq 'element' -and $e.Tag -eq 'summary') { $titre = Get-TexteEnLigne $e; continue }
            }
            $copie = @{ Type = 'element'; Tag = 'div'; Children = (New-Object System.Collections.Generic.List[object]); Attrs = [ordered]@{} }
            foreach ($e in $c.Children) { if (-not ($e.Type -eq 'element' -and $e.Tag -eq 'summary')) { $copie.Children.Add($e) } }
            Get-BlocsDepuisNoeud -Noeud $copie -Sortie $sous
            $Sortie.Add((New-Bloc 'encadre' @{ Genre = 'details'; Titre = $titre; Blocs = $sous }))
            continue
        }
        if ($tag -eq 'div' -and ($cl -contains 'custom-block')) {
            $genre = 'info'
            foreach ($g in 'tip', 'info', 'warning', 'danger', 'details', 'note', 'important', 'caution') { if ($cl -contains $g) { $genre = $g } }
            $sous = New-Object System.Collections.Generic.List[object]
            Get-BlocsDepuisNoeud -Noeud $c -Sortie $sous
            $titre = ''
            $reste = New-Object System.Collections.Generic.List[object]
            foreach ($b in $sous) {
                if ($b.Type -eq 'titre-encadre' -and -not $titre) { $titre = $b.Texte } else { $reste.Add($b) }
            }
            $Sortie.Add((New-Bloc 'encadre' @{ Genre = $genre; Titre = $titre; Blocs = $reste }))
            continue
        }
        if ($tag -eq 'blockquote') {
            $sous = New-Object System.Collections.Generic.List[object]
            Get-BlocsDepuisNoeud -Noeud $c -Sortie $sous
            $Sortie.Add((New-Bloc 'encadre' @{ Genre = 'citation'; Titre = ''; Blocs = $sous }))
            continue
        }
        if ($tag -in @('script', 'style', 'button', 'svg', 'nav', 'aside', 'footer', 'header', 'hr', 'noscript', 'template', 'form', 'input', 'select')) { continue }
        if ($tag -eq 'span' -or $tag -eq 'a' -or $tag -eq 'strong' -or $tag -eq 'em' -or $tag -eq 'code') {
            $t = Get-TexteEnLigne $c
            if ($t) { $Sortie.Add((New-Bloc 'para' @{ Texte = $t; Codes = (Get-CodesEnLigne $t) })) }
            continue
        }
        Get-BlocsDepuisNoeud -Noeud $c -Sortie $Sortie
    }
}

function Get-HtmlDescendants {
    param($Noeud)
    $r = New-Object System.Collections.Generic.List[object]
    $pile = New-Object System.Collections.Generic.Stack[object]
    for ($i = $Noeud.Children.Count - 1; $i -ge 0; $i--) { $pile.Push($Noeud.Children[$i]) }
    while ($pile.Count -gt 0) {
        $x = $pile.Pop()
        if ($x.Type -ne 'element') { continue }
        $r.Add($x)
        for ($i = $x.Children.Count - 1; $i -ge 0; $i--) { $pile.Push($x.Children[$i]) }
    }
    return , $r
}

function ConvertTo-BlocTable {
    param($Table)
    $entetes = New-Object System.Collections.Generic.List[string]
    $lignes = New-Object System.Collections.Generic.List[object]
    foreach ($tr in (Get-HtmlDescendants $Table)) {
        if ($tr.Tag -ne 'tr') { continue }
        $cellules = New-Object System.Collections.Generic.List[string]
        $toutesTh = $true
        foreach ($td in (Get-HtmlEnfantsElements $tr)) {
            if ($td.Tag -ne 'td' -and $td.Tag -ne 'th') { continue }
            if ($td.Tag -ne 'th') { $toutesTh = $false }
            $cellules.Add((Get-TexteEnLigne $td))
        }
        $dansThead = $false
        foreach ($a in (Get-HtmlAncetres $tr)) { if ($a.Tag -eq 'thead') { $dansThead = $true } }
        if (($dansThead -or ($toutesTh -and $lignes.Count -eq 0)) -and $entetes.Count -eq 0) { $entetes.AddRange($cellules) }
        else { $lignes.Add($cellules) }
    }
    return (New-Bloc 'table' @{ Entetes = $entetes; Lignes = $lignes })
}

function Get-TypeUnite {
    param([string]$Titre, [int]$Niveau)
    $n = ConvertTo-TexteNormalise $Titre
    if ($n -match '^tache\s+(\d+(?:\.\d+)?)') { return @{ Type = 'tache'; Id = 'T' + $Matches[1] } }
    if ($n -match '^exercice\s+(\d+)') { return @{ Type = 'exercice'; Id = 'Ex' + $Matches[1] } }
    if ($n -match '^bonus\s+(\d+)') { return @{ Type = 'bonus'; Id = 'B' + $Matches[1] } }
    if ($n -match '^etape\s+(\d+)') { return @{ Type = 'tache'; Id = 'E' + $Matches[1] } }
    if ($n -match '^question\s+(\d+)') { return @{ Type = 'tache'; Id = 'Q' + $Matches[1] } }
    if ($n -match '^mission\s+(\d+)') { return @{ Type = 'mission'; Id = 'M' + $Matches[1] } }
    if ($n -match '^partie\s+(\d+)') { return @{ Type = 'mission'; Id = 'M' + $Matches[1] } }
    if ($n -match '^pour aller plus loin') { return @{ Type = 'bonus-intro'; Id = 'Bonus' } }
    if ($n -match '^rendu') { return @{ Type = 'rendu'; Id = 'Rendu' } }
    if ($n -match '^ce que vous allez apprendre|^objectifs?') { return @{ Type = 'apprendre'; Id = 'Apprendre' } }
    if ($Niveau -le 2) { return @{ Type = 'mission'; Id = 'S' + (Get-Slug $Titre) } }
    return @{ Type = 'tache'; Id = 'S' + (Get-Slug $Titre) }
}

function ConvertTo-Unites {
    # Decoupe une liste plate de blocs en unites (par titres h2/h3).
    param($Blocs)
    $unites = New-Object System.Collections.Generic.List[object]
    $courante = @{ Id = 'Intro'; Type = 'intro'; Titre = 'Introduction'; Mission = ''; Blocs = (New-Object System.Collections.Generic.List[object]) }
    $unites.Add($courante)
    $mission = ''
    $missionType = 'intro'
    $titreDoc = ''
    foreach ($b in $Blocs) {
        if ($b.Type -eq 'titre') {
            if ($b.Niveau -eq 1) { if (-not $titreDoc) { $titreDoc = $b.Texte }; continue }
            $tu = Get-TypeUnite -Titre $b.Texte -Niveau $b.Niveau
            if ($b.Niveau -le 2) { $mission = $b.Texte; $missionType = $tu.Type }
            $type = $tu.Type
            if ($missionType -eq 'bonus-intro' -and $type -eq 'tache') { $type = 'bonus' }
            $id = $tu.Id
            $k = 2
            while (@($unites | Where-Object { $_.Id -eq $id }).Count -gt 0) { $id = $tu.Id + '_' + $k; $k++ }
            $courante = @{ Id = $id; Type = $type; Titre = $b.Texte; Mission = $mission; Niveau = $b.Niveau; Blocs = (New-Object System.Collections.Generic.List[object]) }
            $unites.Add($courante)
            continue
        }
        $courante.Blocs.Add($b)
    }
    return @{ Unites = $unites; TitreDoc = $titreDoc }
}

function Get-ConteneurPrincipal {
    param($Doc)
    foreach ($sel in '.vp-doc', 'main .content', 'main', 'article', '#content', '.content', 'body') {
        $r = Select-Html -Doc $Doc -Selecteur $sel
        if ($r.Count -gt 0) { return $r[0] }
    }
    return $Doc.Racine
}

function ConvertFrom-PageConsignes {
    # Point d'entree : HTML d'une page de consignes -> document structure.
    param([Parameter(Mandatory)][string]$Html, [string]$Source = '')
    $doc = ConvertFrom-Html $Html
    $conteneur = Get-ConteneurPrincipal $doc
    $blocs = New-Object System.Collections.Generic.List[object]
    # Le h1 peut etre hors du conteneur principal.
    $h1Dans = $false
    foreach ($d in (Get-HtmlDescendants $conteneur)) { if ($d.Tag -eq 'h1') { $h1Dans = $true; break } }
    if (-not $h1Dans) {
        $h1 = Select-Html -Doc $doc -Selecteur 'h1'
        if ($h1.Count -gt 0) { $blocs.Add((New-Bloc 'titre' @{ Niveau = 1; Texte = (Get-TexteEnLigne $h1[0]) })) }
    }
    Get-BlocsDepuisNoeud -Noeud $conteneur -Sortie $blocs
    $res = ConvertTo-Unites -Blocs $blocs
    $titre = $res.TitreDoc
    if (-not $titre) {
        $tt = Select-Html -Doc $doc -Selecteur 'title'
        if ($tt.Count -gt 0) { $titre = Get-HtmlTexte $tt[0] }
    }
    $url = ''
    $m = [regex]::Match($Html, '<!--\s*ShadowTP[^>]*url=(\S+)')
    if ($m.Success) { $url = $m.Groups[1].Value }
    $canon = Select-Html -Doc $doc -Selecteur 'link[rel=canonical]'
    if (-not $url -and $canon.Count -gt 0) { $url = [string]$canon[0].Attrs['href'] }
    $liens = New-Object System.Collections.Generic.List[string]
    foreach ($a in (Select-Html -Doc $doc -Selecteur 'a[href]')) {
        $h = [string]$a.Attrs['href']
        if ($h -match '\.(docx|zip|pdf|odt)$' -and -not $liens.Contains($h)) { $liens.Add($h) }
    }
    return (New-DocConsignes -Titre $titre -Unites $res.Unites -Source $Source -Url $url -Liens $liens)
}

function New-DocConsignes {
    param([string]$Titre, $Unites, [string]$Source, [string]$Url, $Liens)
    $numero = $null
    $m = [regex]::Match((ConvertTo-TexteNormalise $Titre), '\btp\s*(\d+)')
    if ($m.Success) { $numero = [int]$m.Groups[1].Value }
    return @{ Titre = (ConvertTo-TexteTypo $Titre); Numero = $numero; Source = $Source; Url = $Url; Unites = $Unites; Liens = $Liens }
}

function ConvertFrom-TexteConsignes {
    # Solution de secours : consignes en texte brut (copie Ctrl+A / Ctrl+C sans HTML).
    param([Parameter(Mandatory)][string]$Texte, [string]$Source = 'texte')
    $lignes = @($Texte -split "\r?\n")
    $blocs = New-Object System.Collections.Generic.List[object]
    $langs = @('css', 'html', 'text', 'js', 'javascript', 'powershell', 'bash', 'shell', 'json', 'php', 'csharp', 'cs', 'sql')
    $i = 0
    $titreFait = $false
    while ($i -lt $lignes.Count) {
        $l = $lignes[$i].TrimEnd()
        $n = ConvertTo-TexteNormalise $l
        if ($n -eq '') { $i++; continue }
        if (-not $titreFait -and $n -match '^tp\s*\d+') { $blocs.Add((New-Bloc 'titre' @{ Niveau = 1; Texte = $l.Trim() })); $titreFait = $true; $i++; continue }
        if ($n -match '^(mission|partie)\s+\d+\b|^pour aller plus loin|^rendu$|^ce que vous allez apprendre') { $blocs.Add((New-Bloc 'titre' @{ Niveau = 2; Texte = $l.Trim() })); $i++; continue }
        if ($n -match '^(tache|exercice|bonus)\s+\d+(\.\d+)?\s*-') { $blocs.Add((New-Bloc 'titre' @{ Niveau = 3; Texte = $l.Trim() })); $i++; continue }
        if ($langs -contains $n -and ($i + 1) -lt $lignes.Count) {
            $code = New-Object System.Collections.Generic.List[string]
            $i++
            while ($i -lt $lignes.Count) {
                $c = $lignes[$i]
                if ($c.Trim() -match '^\d+$' -and $code.Count -gt 0) { $i++; break }
                if ($c.Trim() -eq '' -and $code.Count -gt 0 -and ($i + 1) -lt $lignes.Count -and $lignes[$i + 1] -notmatch '^\s') { $i++; break }
                $code.Add($c)
                $i++
            }
            $blocs.Add((New-Bloc 'code' @{ Lang = $n; Code = (($code -join "`n").TrimEnd()) }))
            continue
        }
        if ($l.Contains("`t")) {
            $ent = New-Object System.Collections.Generic.List[string]
            foreach ($x in ($l -split "`t")) { $ent.Add($x.Trim()) }
            $rows = New-Object System.Collections.Generic.List[object]
            $i++
            while ($i -lt $lignes.Count -and $lignes[$i].Contains("`t")) {
                $cells = New-Object System.Collections.Generic.List[string]
                foreach ($x in ($lignes[$i] -split "`t")) { $cells.Add($x.Trim()) }
                $rows.Add($cells); $i++
            }
            $blocs.Add((New-Bloc 'table' @{ Entetes = $ent; Lignes = $rows }))
            continue
        }
        if ($n -match '^(📸\s*)?captures?\s+\d+|^document de restitution|^un indice|^astuce|^attention') {
            $titreE = $l.Trim()
            $sous = New-Object System.Collections.Generic.List[object]
            $i++
            while ($i -lt $lignes.Count -and $lignes[$i].Trim() -ne '') {
                $t = $lignes[$i].Trim()
                $sous.Add((New-Bloc 'para' @{ Texte = $t; Codes = (Get-CodesEnLigne $t) })); $i++
            }
            $genre = 'tip'; if ($n -match 'indice') { $genre = 'details' }
            $blocs.Add((New-Bloc 'encadre' @{ Genre = $genre; Titre = $titreE; Blocs = $sous }))
            continue
        }
        $blocs.Add((New-Bloc 'para' @{ Texte = $l.Trim(); Codes = (Get-CodesEnLigne $l) }))
        $i++
    }
    $res = ConvertTo-Unites -Blocs $blocs
    return (New-DocConsignes -Titre $res.TitreDoc -Unites $res.Unites -Source $Source -Url '' -Liens (New-Object System.Collections.Generic.List[string]))
}

function ConvertFrom-PressePapiersHtml {
    # Extrait le fragment HTML du format CF_HTML de Windows (Version:0.9 StartHTML:...).
    param([string]$Brut)
    if (-not $Brut) { return $null }
    $m = [regex]::Match($Brut, 'StartFragment:(\d+)[\s\S]*?EndFragment:(\d+)')
    $deb = $Brut.IndexOf('<!--StartFragment-->')
    $fin = $Brut.IndexOf('<!--EndFragment-->')
    if ($deb -ge 0 -and $fin -gt $deb) { return ('<html><body><main>' + $Brut.Substring($deb + 20, $fin - $deb - 20) + '</main></body></html>') }
    $h = $Brut.IndexOf('<html', [System.StringComparison]::OrdinalIgnoreCase)
    if ($h -ge 0) { return $Brut.Substring($h) }
    return $null
}

function Get-TexteBlocs {
    # Texte concatene (normalise ou non) d'une liste de blocs, encadres compris.
    param($Blocs, [switch]$Normalise)
    $sb = New-Object System.Text.StringBuilder
    foreach ($b in $Blocs) {
        switch ($b.Type) {
            'para' { [void]$sb.Append($b.Texte + "`n") }
            'image' { [void]$sb.Append('[image : ' + $b.Alt + "]`n") }
            'liste' { foreach ($it in $b.Items) { [void]$sb.Append('- ' + $it.Texte + "`n") } }
            'table' {
                [void]$sb.Append(($b.Entetes -join ' | ') + "`n")
                foreach ($l in $b.Lignes) { [void]$sb.Append(($l -join ' | ') + "`n") }
            }
            'encadre' { [void]$sb.Append($b.Titre + "`n"); [void]$sb.Append((Get-TexteBlocs -Blocs $b.Blocs) + "`n") }
            'code' { [void]$sb.Append('```' + $b.Lang + "`n" + $b.Code + "`n" + '```' + "`n") }
        }
    }
    if ($Normalise) { return (ConvertTo-TexteNormalise $sb.ToString()) }
    return $sb.ToString()
}

function Get-ResumeConsignes {
    # Resume lisible (pour le journal et le rapport).
    param($Consignes)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Titre : ' + $Consignes.Titre + ' (TP ' + $Consignes.Numero + ')')
    foreach ($u in $Consignes.Unites) {
        $compte = @{}
        foreach ($b in $u.Blocs) { if ($compte.ContainsKey($b.Type)) { $compte[$b.Type]++ } else { $compte[$b.Type] = 1 } }
        $det = ($compte.Keys | Sort-Object | ForEach-Object { $_ + '=' + $compte[$_] }) -join ' '
        [void]$sb.AppendLine(('  [{0}] {1} : {2}  ({3})' -f $u.Type, $u.Id, $u.Titre, $det))
    }
    return $sb.ToString()
}

Export-ModuleMember -Function *
