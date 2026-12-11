# ShadowTP - Resolveur.psm1
# Relie un groupe nominal francais ("les trois collections de l'accueil", "le logo",
# "le paragraphe `Attention...`") aux elements REELS du HTML, puis calcule le
# selecteur CSS le plus simple qui designe exactement ces elements.

$script:Determinants = '^(?:(?:tous|toutes) (?:les|vos|ses|leurs) |tout le |toute la |chacun des |chacune des |le |la |les |l''|un |une |des |du |de la |de l''|de |d''|au |aux |a la |a l''|ses |son |sa |leurs |leur |vos |votre |mes |mon |ma |ces |cet |cette |ce |chaque |nos |notre )'

function Remove-Determinants {
    param([string]$Texte)
    $t = $Texte.Trim()
    $avant = $null
    while ($avant -ne $t) { $avant = $t; $t = ([regex]::Replace($t, $script:Determinants, '')).Trim() }
    return $t
}

function Get-Singulier {
    param([string]$Mot)
    $m = $Mot.Trim()
    if ($m -match 'aux$') { return ($m -replace 'aux$', 'al') }
    if ($m -match '[^s]s$') { return $m.Substring(0, $m.Length - 1) }
    return $m
}

function Get-GroupesTitres {
    # Dans un conteneur, groupes "titre + elements qui suivent" pour le niveau de titre le plus haut
    # parmi les enfants qui ne sont pas le premier titre du conteneur.
    param($Conteneur)
    $enfants = Get-HtmlEnfantsElements $Conteneur
    $niveaux = @()
    foreach ($e in $enfants) { if ($e.Tag -match '^h([1-6])$') { $niveaux += [int]$Matches[1] } }
    if ($niveaux.Count -eq 0) { return , (New-Object System.Collections.Generic.List[object]) }
    $min = ($niveaux | Measure-Object -Minimum).Minimum
    # Si le premier titre est unique a ce niveau (titre du conteneur), on descend d'un niveau.
    $nbMin = @($niveaux | Where-Object { $_ -eq $min }).Count
    if ($nbMin -eq 1 -and @($niveaux | Where-Object { $_ -gt $min }).Count -gt 0) {
        $min = (@($niveaux | Where-Object { $_ -gt $min }) | Measure-Object -Minimum).Minimum
    }
    $groupes = New-Object System.Collections.Generic.List[object]
    $courant = $null
    foreach ($e in $enfants) {
        if ($e.Tag -match '^h([1-6])$') {
            $niv = [int]$Matches[1]
            if ($niv -eq $min) { $courant = New-Object System.Collections.Generic.List[object]; $courant.Add($e); $groupes.Add($courant); continue }
            if ($niv -lt $min) { $courant = $null; continue }
        }
        if ($null -ne $courant) { $courant.Add($e) }
    }
    return , $groupes
}

function New-Resolution {
    return @{ Elements = (New-Object System.Collections.Generic.List[object]); Groupes = $null; Selecteur = $null; Source = ''; Confiance = 'certaine'; Quantite = $null; Pages = $null; Explication = ''; Conteneur = $null }
}

function Add-ResElement {
    param($Res, [string]$Page, $Noeud)
    foreach ($x in $Res.Elements) { if ([object]::ReferenceEquals($x.Noeud, $Noeud)) { return } }
    $Res.Elements.Add(@{ Page = $Page; Noeud = $Noeud })
}

function Get-PagesPortee {
    param($Projet, $Pages)
    if ($null -eq $Pages -or $Pages.Count -eq 0 -or $Pages -contains '*') { return @($Projet.Pages.Keys) }
    return @($Pages)
}

function Test-DansPortee {
    param($Noeud, $Portee)
    if ($null -eq $Portee) { return $true }
    $x = $Noeud.Parent
    while ($null -ne $x) { if ([object]::ReferenceEquals($x, $Portee)) { return $true }; $x = $x.Parent }
    return $false
}

function Resolve-Cible {
    # $Phrase : texte marque et normalise (voir ConvertTo-TexteMarque). $Codes : codes en ligne.
    # $Portee : @{ Page; Noeud } pour chercher a l'interieur d'un element.
    param($Projet, [string]$Phrase, $Codes, $Pages = $null, $Portee = $null, $Definitions = $null)
    $res = New-Resolution
    $ph = $Phrase.Trim().Trim(',', ':', '.').Trim()
    # Qualificatif de page : "... de l'agenda", "... de votre page coup de coeur", "... sur les cinq pages"
    $m = [regex]::Match($ph, '^(?<nom>.+?)\s+(?:de|du|dans|sur|des)\s+(?<page>(?:l''|la |le |les |votre |vos )?(?:page |pages )?(?:accueil|agenda|catalogue|infos|coup de coeur|cinq pages|toutes les pages|' + [char]0x27E6 + 'FICH:\d+' + [char]0x27E7 + ').*)$')
    if ($m.Success) {
        $pg = Find-PagesDansTexte -Projet $Projet -Texte $m.Groups['page'].Value -Codes (Get-CodesDansTexte $m.Groups['page'].Value $Codes)
        if ($pg.Count -gt 0) { $Pages = $pg; $ph = $m.Groups['nom'].Value }
    }
    $pagesP = Get-PagesPortee -Projet $Projet -Pages $Pages
    if ($null -ne $Portee) { $pagesP = @($Portee.Page) }
    $res.Pages = $pagesP
    $nom = Remove-Determinants $ph
    # Quantite
    $mq = [regex]::Match($nom, '^(\d+|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|douze)\s+(.+)$')
    if ($mq.Success) { $res.Quantite = ConvertTo-Nombre $mq.Groups[1].Value; $nom = Remove-Determinants $mq.Groups[2].Value }
    $nomSansCodes = (Remove-Marqueurs -Texte $nom -Codes $Codes)
    $res.Explication = $nom

    # 1. Codes explicites
    $codesNom = Get-CodesDansTexte $nom $Codes
    $sel = $null
    $texteCible = $null
    foreach ($c in $codesNom) {
        if ($c.Type -eq 'SEL') { $sel = $c.Valeur.Trim() }
        elseif ($c.Type -eq 'HTML') { $mm = [regex]::Match($c.Valeur, '^<([a-zA-Z][a-zA-Z0-9]*)'); if ($mm.Success) { $sel = $mm.Groups[1].Value.ToLowerInvariant() } }
        elseif ($c.Type -eq 'TXT' -or $c.Type -eq 'DECL' -or $c.Type -eq 'LONG' -or $c.Type -eq 'COUL') { $texteCible = $c.Valeur }
    }
    if ($texteCible) {
        $tag = ''
        $avant = ConvertTo-TexteNormalise ([regex]::Replace($nom, [char]0x27E6 + '.*$', ''))
        if ($avant -match 'paragraphe') { $tag = 'p' } elseif ($avant -match 'lien') { $tag = 'a' } elseif ($avant -match 'titre') { $tag = 'h1, h2, h3, h4, h5, h6' } elseif ($avant -match 'bouton') { $tag = 'a, button' } elseif ($avant -match 'element|ligne|cellule') { $tag = 'li, td, th, p' }
        $tn = ConvertTo-TexteNormalise $texteCible
        $tnCourt = $tn.TrimEnd('.', ' ', [char]0x2026).Replace('...', '').Trim()
        foreach ($rel in $pagesP) {
            $doc = $Projet.Pages[$rel].Doc
            $cands = $doc.Elements
            if ($tag) { $cands = Select-Html -Doc $doc -Selecteur $tag }
            $meilleur = $null; $score = 0
            foreach ($e in $cands) {
                if ($e.Tag -in @('html', 'body', 'head', 'main', 'section', 'article', 'header', 'footer', 'nav', 'ul', 'ol', 'div', 'table', 'tbody', 'thead')) { if (-not $tag) { continue } }
                if (-not (Test-DansPortee -Noeud $e -Portee $(if ($Portee) { $Portee.Noeud } else { $null }))) { continue }
                $te = ConvertTo-TexteNormalise (Get-HtmlTexte $e)
                $s = 0
                if ($te -eq $tn) { $s = 3 } elseif ($tnCourt.Length -ge 8 -and $te.StartsWith($tnCourt)) { $s = 2 } elseif ($tnCourt.Length -ge 8 -and $te.Contains($tnCourt)) { $s = 1 }
                if ($s -gt $score -or ($s -eq $score -and $s -gt 0 -and $null -ne $meilleur -and $e.Start -gt $meilleur.Start -and (Test-DansPortee -Noeud $e -Portee $meilleur))) { $meilleur = $e; $score = $s }
            }
            if ($null -ne $meilleur) { Add-ResElement -Res $res -Page $rel -Noeud $meilleur }
        }
        $res.Source = 'texte'
        if ($res.Elements.Count -gt 0) { return $res }
    }
    if ($sel) {
        $sel = $sel.Trim('<', '>', ' ')
        foreach ($rel in $pagesP) {
            $dans = $null; if ($Portee) { $dans = $Portee.Noeud }
            foreach ($e in (Select-Html -Doc $Projet.Pages[$rel].Doc -Selecteur $sel -Dans $dans)) { Add-ResElement -Res $res -Page $rel -Noeud $e }
        }
        $res.Selecteur = $sel; $res.Source = 'code'
        return $res
    }

    $n = ($nomSansCodes -replace '[`<>]', '').Trim()
    $n = [regex]::Replace($n, '\s+(?:horizontal|vertical|principal|principale|de la page)$', '')
    # 2. Definitions donnees par les consignes ("Une collection, c'est un <h3> et son <p>")
    if ($null -ne $Definitions) {
        $sing = Get-Singulier (($n -split ' ')[-1])
        if ($Definitions.ContainsKey($sing)) {
            $def = $Definitions[$sing]
            $res.Groupes = New-Object System.Collections.Generic.List[object]
            foreach ($rel in $pagesP) {
                $doc = $Projet.Pages[$rel].Doc
                foreach ($e in (Select-Html -Doc $doc -Selecteur $def.Tags[0])) {
                    $g = New-Object System.Collections.Generic.List[object]
                    $g.Add($e)
                    $x = $e
                    for ($k = 1; $k -lt $def.Tags.Count; $k++) {
                        $x = Get-HtmlFrereSuivant $x
                        if ($null -eq $x -or $x.Tag -ne $def.Tags[$k]) { $g = $null; break }
                        $g.Add($x)
                    }
                    if ($null -ne $g) { $res.Groupes.Add(@{ Page = $rel; Noeuds = $g }) }
                }
            }
            # Si plusieurs ensembles, on garde ceux de la section dont le titre evoque le nom.
            if ($res.Groupes.Count -gt 0) {
                $filtre = New-Object System.Collections.Generic.List[object]
                foreach ($g in $res.Groupes) {
                    $parent = $g.Noeuds[0].Parent
                    $h = $null
                    foreach ($c in (Get-HtmlEnfantsElements $parent)) { if ($c.Tag -match '^h[1-6]$') { $h = $c; break } }
                    if ($null -ne $h -and (ConvertTo-TexteNormalise (Get-HtmlTexte $h)).Contains((Get-Singulier (($n -split ' ')[-1])))) { $filtre.Add($g) }
                }
                if ($filtre.Count -gt 0) { $res.Groupes = $filtre }
                $res.Source = 'definition'
                foreach ($g in $res.Groupes) { Add-ResElement -Res $res -Page $g.Page -Noeud $g.Noeuds[0] }
                return $res
            }
        }
    }
    # 3. Lexique
    $regles = Get-Regles
    $terme = $null
    foreach ($t in $regles.Termes) {
        $mot = ConvertTo-TexteNormalise $t.Mot
        if ($n -eq $mot -or $n -eq ('l''' + $mot) -or (Remove-Determinants $mot) -eq $n) { $terme = $t; break }
    }
    if ($null -eq $terme) {
        foreach ($t in $regles.Termes) {
            $mot = ConvertTo-TexteNormalise $t.Mot
            if ($n.StartsWith($mot + ' ') -or $n.EndsWith(' ' + $mot)) { $terme = $t; break }
        }
    }
    # 3b. Classe ou identifiant existant (prioritaire si le nom correspond exactement a une classe)
    $slug = Get-Slug $n
    $candidats = @($slug, (Get-Singulier $slug), ($slug + 's'))
    $classes = Get-ClassesProjet $Projet
    foreach ($cs in $candidats) {
        if (-not $cs) { continue }
        if ($classes.ContainsKey($cs) -and ($null -eq $terme -or $terme.Strategie -eq 'cartes' -or $terme.Strategie -eq 'bouton')) {
            if ($null -ne $terme -and $terme.Strategie -eq 'cartes' -and $cs -ne (Get-Singulier $slug) -and $classes.ContainsKey((Get-Singulier $slug))) { $cs = Get-Singulier $slug }
            $selC = '.' + $cs
            foreach ($rel in $pagesP) {
                $dans = $null; if ($Portee) { $dans = $Portee.Noeud }
                foreach ($e in (Select-Html -Doc $Projet.Pages[$rel].Doc -Selecteur $selC -Dans $dans)) { Add-ResElement -Res $res -Page $rel -Noeud $e }
            }
            if ($res.Elements.Count -gt 0) { $res.Selecteur = $selC; $res.Source = 'classe'; return $res }
        }
        foreach ($rel in $pagesP) {
            foreach ($e in (Select-Html -Doc $Projet.Pages[$rel].Doc -Selecteur ('#' + $cs))) { Add-ResElement -Res $res -Page $rel -Noeud $e }
        }
        if ($res.Elements.Count -gt 0) { $res.Selecteur = '#' + $cs; $res.Source = 'id'; return $res }
    }
    if ($null -ne $terme) {
        $res.Source = 'lexique'
        if ($terme.Strategie) {
            Invoke-Strategie -Projet $Projet -Strategie $terme.Strategie -Res $res -Pages $pagesP -Portee $Portee -Nom $n
            if ($res.Elements.Count -gt 0) { return $res }
        }
        if ($terme.Selecteur) {
            foreach ($rel in $pagesP) {
                $dans = $null; if ($Portee) { $dans = $Portee.Noeud }
                foreach ($e in (Select-Html -Doc $Projet.Pages[$rel].Doc -Selecteur $terme.Selecteur -Dans $dans)) { Add-ResElement -Res $res -Page $rel -Noeud $e }
            }
            $res.Selecteur = $terme.Selecteur
            if ($terme.Conteneur) { $res.Conteneur = $terme.Conteneur }
            if ($res.Elements.Count -gt 0) { return $res }
        }
    }
    # 4. Section dont le titre evoque le nom : ses sous-parties (pluriel) ou la section (singulier).
    $motCle = Get-Singulier (($n -split ' ')[-1])
    if ($motCle.Length -ge 3) {
        foreach ($rel in $pagesP) {
            $doc = $Projet.Pages[$rel].Doc
            foreach ($cont in (Select-Html -Doc $doc -Selecteur 'section, article, div, aside')) {
                $h = $null
                foreach ($c in (Get-HtmlEnfantsElements $cont)) { if ($c.Tag -match '^h[1-6]$') { $h = $c; break } }
                if ($null -eq $h) { continue }
                $th = ConvertTo-TexteNormalise (Get-HtmlTexte $h)
                if (-not ($th -match ('(^|[^a-z])' + [regex]::Escape($motCle) + 's?($|[^a-z])'))) { continue }
                $pluriel = $n -match 's$' -or $null -ne $res.Quantite
                if ($pluriel) {
                    $grp = Get-GroupesTitres $cont
                    if ($grp.Count -gt 0) {
                        $res.Groupes = New-Object System.Collections.Generic.List[object]
                        foreach ($g in $grp) {
                            # Groupe deja enveloppe ? (un seul element div)
                            $res.Groupes.Add(@{ Page = $rel; Noeuds = $g })
                            Add-ResElement -Res $res -Page $rel -Noeud $g[0]
                        }
                        $res.Source = 'section'; $res.Confiance = 'probable'
                        $res.Conteneur = $cont
                        return $res
                    }
                    # Sous-parties deja enveloppees dans des div (ou articles)
                    $enf = @(Get-HtmlEnfantsElements $cont | Where-Object { $_.Tag -notmatch '^h[1-6]$' })
                    $blocs = @($enf | Where-Object { $_.Tag -in @('div', 'article', 'li') })
                    if ($blocs.Count -ge 2) { foreach ($b in $blocs) { Add-ResElement -Res $res -Page $rel -Noeud $b }; $res.Source = 'section'; $res.Confiance = 'probable'; return $res }
                    foreach ($b in $enf) {
                        $sous = @(Get-HtmlEnfantsElements $b | Where-Object { $_.Tag -in @('div', 'article', 'li') })
                        if ($sous.Count -ge 2) { foreach ($s in $sous) { Add-ResElement -Res $res -Page $rel -Noeud $s }; $res.Source = 'section'; $res.Confiance = 'probable'; return $res }
                    }
                }
                Add-ResElement -Res $res -Page $rel -Noeud $cont
                $res.Source = 'section'; $res.Confiance = 'probable'
                return $res
            }
        }
    }
    $res.Source = 'inconnu'
    $res.Confiance = 'incertaine'
    return $res
}

function Invoke-Strategie {
    param($Projet, [string]$Strategie, $Res, $Pages, $Portee, [string]$Nom)
    $dansNoeud = $null
    if ($Portee) { $dansNoeud = $Portee.Noeud }
    foreach ($rel in $Pages) {
        $doc = $Projet.Pages[$rel].Doc
        switch ($Strategie) {
            'logo' {
                foreach ($e in (Select-Html -Doc $doc -Selecteur 'img' -Dans $dansNoeud)) {
                    $t = ConvertTo-TexteNormalise ([string]$e.Attrs['src'] + ' ' + [string]$e.Attrs['alt'] + ' ' + [string]$e.Attrs['class'] + ' ' + [string]$e.Attrs['id'])
                    if ($t -match 'logo') { Add-ResElement -Res $Res -Page $rel -Noeud $e; break }
                }
            }
            'couverture' {
                $cands = @(Select-Html -Doc $doc -Selecteur 'main img, article img, section img, img' -Dans $dansNoeud | Where-Object { (ConvertTo-TexteNormalise ([string]$_.Attrs['src'] + ' ' + [string]$_.Attrs['alt'])) -notmatch 'logo' })
                $pref = @($cands | Where-Object { (ConvertTo-TexteNormalise ([string]$_.Attrs['src'] + ' ' + [string]$_.Attrs['alt'] + ' ' + [string]$_.Attrs['id'] + ' ' + [string]$_.Attrs['class'])) -match 'couverture|cover|livre|oeuvre|affiche|jaquette' })
                if ($pref.Count -gt 0) { Add-ResElement -Res $Res -Page $rel -Noeud $pref[0] }
                elseif ($cands.Count -gt 0) { Add-ResElement -Res $Res -Page $rel -Noeud $cands[0]; $Res.Confiance = 'probable' }
            }
            'image' {
                $cands = @(Select-Html -Doc $doc -Selecteur 'img' -Dans $dansNoeud)
                if ($null -eq $dansNoeud) { $cands = @($cands | Where-Object { (ConvertTo-TexteNormalise ([string]$_.Attrs['src'] + ' ' + [string]$_.Attrs['alt'])) -notmatch 'logo' }) }
                foreach ($e in $cands) { Add-ResElement -Res $Res -Page $rel -Noeud $e }
            }
            'adresse' {
                $racine = $dansNoeud
                if ($null -eq $racine) { $f = Select-Html -Doc $doc -Selecteur 'footer'; if ($f.Count -gt 0) { $racine = $f[0] } }
                $meilleur = $null
                foreach ($e in (Select-Html -Doc $doc -Selecteur 'p, address, span, li, div' -Dans $racine)) {
                    $t = ConvertTo-TexteNormalise (Get-HtmlTexte $e)
                    if ($t -match '\b\d{5}\b|\b(rue|place|avenue|boulevard|bd|chemin|allee|quai|impasse)\b') {
                        if ($null -eq $meilleur -or (Test-DansPortee -Noeud $e -Portee $meilleur)) { $meilleur = $e }
                    }
                }
                if ($null -ne $meilleur) { Add-ResElement -Res $Res -Page $rel -Noeud $meilleur }
            }
            'auteur' {
                $racine = $dansNoeud
                if ($null -eq $racine) { $f = Select-Html -Doc $doc -Selecteur 'footer'; if ($f.Count -gt 0) { $racine = $f[0] } }
                $meilleur = $null
                foreach ($e in (Select-Html -Doc $doc -Selecteur 'p, span, li, div, small' -Dans $racine)) {
                    $t = ConvertTo-TexteNormalise (Get-HtmlTexte $e)
                    if ($t -match 'realise par|realisee par|\bnom\b|auteur|prenom|' + [char]0x00A9 + '|copyright|conception') {
                        if ($null -eq $meilleur -or (Test-DansPortee -Noeud $e -Portee $meilleur)) { $meilleur = $e }
                    }
                }
                if ($null -ne $meilleur) { Add-ResElement -Res $Res -Page $rel -Noeud $meilleur }
            }
            'titre' {
                if ($null -ne $dansNoeud) {
                    $h = Select-Html -Doc $doc -Selecteur 'h1, h2, h3, h4, h5, h6' -Dans $dansNoeud
                    if ($h.Count -gt 0) {
                        # premier titre dans l'ordre du document
                        $premier = $h[0]; foreach ($x in $h) { if ($x.Start -lt $premier.Start) { $premier = $x } }
                        Add-ResElement -Res $Res -Page $rel -Noeud $premier
                    }
                }
                else { foreach ($e in (Select-Html -Doc $doc -Selecteur 'h1')) { Add-ResElement -Res $Res -Page $rel -Noeud $e } }
            }
            'texte' {
                if ($null -ne $dansNoeud) {
                    foreach ($e in (Get-HtmlEnfantsElements $dansNoeud)) { if ($e.Tag -ne 'img' -and $e.Tag -ne 'figure' -and $e.Tag -ne 'picture') { Add-ResElement -Res $Res -Page $rel -Noeud $e } }
                }
            }
            'cartes' {
                $c = Select-Html -Doc $doc -Selecteur '.carte' -Dans $dansNoeud
                if ($c.Count -eq 0) { $c = Select-Html -Doc $doc -Selecteur 'article' -Dans $dansNoeud }
                if ($c.Count -eq 0) { $c = Select-Html -Doc $doc -Selecteur '.cartes > *' -Dans $dansNoeud }
                foreach ($e in $c) { Add-ResElement -Res $Res -Page $rel -Noeud $e }
            }
            'introduction' {
                $c = Select-Html -Doc $doc -Selecteur '.intro' -Dans $dansNoeud
                if ($c.Count -eq 0) {
                    foreach ($h in (Select-Html -Doc $doc -Selecteur 'h1' -Dans $dansNoeud)) {
                        $s = Get-HtmlFrereSuivant $h
                        if ($null -ne $s -and $s.Tag -eq 'p') { Add-ResElement -Res $Res -Page $rel -Noeud $s }
                    }
                }
                foreach ($e in $c) { Add-ResElement -Res $Res -Page $rel -Noeud $e }
            }
            'premier-enfant' { if ($null -ne $dansNoeud) { $e = Get-HtmlEnfantsElements $dansNoeud; if ($e.Count -gt 0) { Add-ResElement -Res $Res -Page $rel -Noeud $e[0] } } }
            'dernier-enfant' { if ($null -ne $dansNoeud) { $e = Get-HtmlEnfantsElements $dansNoeud; if ($e.Count -gt 0) { Add-ResElement -Res $Res -Page $rel -Noeud $e[$e.Count - 1] } } }
            'bouton' {
                $c = Select-Html -Doc $doc -Selecteur '.bouton' -Dans $dansNoeud
                if ($c.Count -eq 0) { $c = Select-Html -Doc $doc -Selecteur 'button, .btn' -Dans $dansNoeud }
                foreach ($e in $c) { Add-ResElement -Res $Res -Page $rel -Noeud $e }
            }
        }
    }
}

# --------------------------------------------------------------------------
# Selecteur optimal
# --------------------------------------------------------------------------

function Test-EnsemblesEgaux {
    param($A, $B)
    if ($A.Count -ne $B.Count) { return $false }
    foreach ($x in $A) {
        $trouve = $false
        foreach ($y in $B) { if ([object]::ReferenceEquals($x.Noeud, $y.Noeud)) { $trouve = $true; break } }
        if (-not $trouve) { return $false }
    }
    return $true
}

function Get-NomsAncetre {
    # Designations CSS possibles d'un ancetre : #id, .classe, balise semantique.
    param($Noeud)
    $r = New-Object System.Collections.Generic.List[string]
    if ($Noeud.Attrs.Contains('id') -and $Noeud.Attrs['id']) { $r.Add('#' + $Noeud.Attrs['id']) }
    foreach ($c in (Get-HtmlClasses $Noeud)) { $r.Add('.' + $c) }
    if ($Noeud.Tag -in @('header', 'nav', 'main', 'footer', 'aside', 'section', 'article', 'table', 'thead', 'tbody', 'ul', 'ol', 'form', 'figure', 'li', 'tr', 'body')) { $r.Add($Noeud.Tag) }
    return , $r
}

function Get-SelecteurOptimal {
    # Renvoie @{ Selecteur; Exact; Extra } : selecteur le plus simple qui designe exactement $Elements
    # dans les pages $Pages (par defaut, celles qui partagent la feuille de style).
    param($Projet, $Elements, $Pages = $null, [string]$Indice = '', [switch]$PrefererDescendant)
    if ($Elements.Count -eq 0) { return $null }
    if ($null -eq $Pages) { $Pages = @($Projet.Pages.Keys) }
    $cands = New-Object System.Collections.Generic.List[string]
    if ($Indice) { $cands.Add($Indice) }
    $premier = $Elements[0].Noeud
    if ($Elements.Count -eq 1 -and $premier.Attrs.Contains('id') -and $premier.Attrs['id']) { $cands.Add('#' + $premier.Attrs['id']) }
    $classesCommunes = $null
    foreach ($e in $Elements) {
        $cl = Get-HtmlClasses $e.Noeud
        if ($null -eq $classesCommunes) { $classesCommunes = @($cl) } else { $classesCommunes = @($classesCommunes | Where-Object { $cl -contains $_ }) }
    }
    foreach ($c in $classesCommunes) { $cands.Add('.' + $c) }
    $tags = @($Elements | ForEach-Object { $_.Noeud.Tag } | Select-Object -Unique)
    $tag = $null
    if ($tags.Count -eq 1) { $tag = $tags[0]; $cands.Add($tag) }
    # Ancetres communs (noms possibles), du plus proche au plus lointain
    if ($tag) {
        $nomsCommuns = $null
        foreach ($e in $Elements) {
            $noms = New-Object System.Collections.Generic.List[string]
            $direct = New-Object System.Collections.Generic.List[string]
            $niv = 0
            foreach ($a in (Get-HtmlAncetres $e.Noeud)) {
                $niv++
                foreach ($nm in (Get-NomsAncetre $a)) { if (-not $noms.Contains($nm)) { $noms.Add($nm) }; if ($niv -eq 1) { $direct.Add($nm) } }
                if ($niv -ge 5) { break }
            }
            if ($null -eq $nomsCommuns) { $nomsCommuns = @($noms) } else { $nomsCommuns = @($nomsCommuns | Where-Object { $noms -contains $_ }) }
        }
        foreach ($nm in $nomsCommuns) {
            if ($nm -eq 'body') { continue }
            if ($PrefererDescendant) { $cands.Add($nm + ' ' + $tag); $cands.Add($nm + ' > ' + $tag) }
            else { $cands.Add($nm + ' ' + $tag); $cands.Add($nm + ' > ' + $tag) }
        }
        foreach ($nm in $nomsCommuns) {
            if ($nm -eq 'body') { continue }
            $cands.Add($nm + ' > ' + $tag + ':first-child'); $cands.Add($nm + ' > ' + $tag + ':last-child')
            $cands.Add($nm + ' ' + $tag + ':first-child'); $cands.Add($nm + ' ' + $tag + ':last-child')
        }
    }
    $meilleurApprox = $null
    foreach ($s in $cands) {
        $trouves = Select-Projet -Projet $Projet -Selecteur $s -Pages $Pages
        $tousInclus = $true
        foreach ($e in $Elements) {
            $ok = $false
            foreach ($t in $trouves) { if ([object]::ReferenceEquals($t.Noeud, $e.Noeud)) { $ok = $true; break } }
            if (-not $ok) { $tousInclus = $false; break }
        }
        if (-not $tousInclus) { continue }
        if ($trouves.Count -eq $Elements.Count) { return @{ Selecteur = $s; Exact = $true; Extra = 0 } }
        if ($s -eq $Indice) { return @{ Selecteur = $s; Exact = $false; Extra = ($trouves.Count - $Elements.Count) } }
        if ($null -eq $meilleurApprox -or ($trouves.Count - $Elements.Count) -lt $meilleurApprox.Extra) { $meilleurApprox = @{ Selecteur = $s; Exact = $false; Extra = ($trouves.Count - $Elements.Count) } }
    }
    return $meilleurApprox
}

Export-ModuleMember -Function *
