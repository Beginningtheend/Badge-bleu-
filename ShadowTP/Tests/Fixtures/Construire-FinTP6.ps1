# ShadowTP - Construire-FinTP6.ps1
# Fabrique un dossier "mediatheque" dans l'etat ou l'a un eleve A LA FIN DU TP 6
# (point de depart du TP 7, qui n'a pas de dossier de depart officiel).
# Base : le dossier de depart officiel du TP 4 (Tests/Corpus), puis les etapes des
# TP 4, 5 et 6 appliquees a la main, comme le ferait un eleve. C'est un outil de
# TEST : le moteur ne l'utilise jamais.
param(
    [Parameter(Mandatory)][string]$Destination,
    [string]$Corpus = (Join-Path (Split-Path $PSScriptRoot -Parent) 'Corpus')
)
$ErrorActionPreference = 'Stop'
$depart = Join-Path $Corpus 'zip/mediatheque-depart-tp4/mediatheque'
if (-not (Test-Path $depart)) { throw "Corpus absent : lancez d'abord Tests/Telecharger-Corpus.ps1 ($depart)" }
if (Test-Path $Destination) { Remove-Item -Recurse -Force $Destination }
Copy-Item -Recurse $depart $Destination
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Lire([string]$rel) { return [System.IO.File]::ReadAllText((Join-Path $Destination $rel), $utf8) }
function Ecrire([string]$rel, [string]$t) {
    $c = Join-Path $Destination $rel
    $d = Split-Path $c -Parent
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    [System.IO.File]::WriteAllText($c, $t, $utf8)
}
function Remplacer([string]$t, [string]$a, [string]$b) {
    if (-not $t.Contains($a)) { throw "Texte introuvable : $a" }
    return $t.Replace($a, $b)
}

# --- TP 4 : menu Catalogue, page catalogue, tableaux des infos -----------------
foreach ($rel in @('index.html', 'infos.html', 'agenda.html')) {
    $t = Lire $rel
    $t = Remplacer $t "                <li><a href=`"infos.html`">Infos pratiques</a></li>`n" ("                <li><a href=`"infos.html`">Infos pratiques</a></li>`n                <li><a href=`"catalogue.html`">Catalogue</a></li>`n")
    Ecrire $rel $t
}
$rel = 'coups-de-coeur/mon-coup-de-coeur.html'
$t = Lire $rel
$t = Remplacer $t "                <li><a href=`"../infos.html`">Infos pratiques</a></li>`n" ("                <li><a href=`"../infos.html`">Infos pratiques</a></li>`n                <li><a href=`"../catalogue.html`">Catalogue</a></li>`n")
Ecrire $rel $t

$agenda = Lire 'agenda.html'
$debutMain = $agenda.IndexOf('    <main>')
$finMain = $agenda.IndexOf('    </main>') + '    </main>'.Length
$livres = @(
    @(1, 'Dune', 'Frank Herbert', 'Science-fiction', 1965),
    @(2, 'Le Petit Prince', 'Antoine de Saint-Exupéry', 'Conte', 1943),
    @(3, 'Harry Potter à l''école des sorciers', 'J. K. Rowling', 'Fantasy', 1997),
    @(4, 'La Horde du Contrevent', 'Alain Damasio', 'Science-fiction', 2004),
    @(5, 'L''Étranger', 'Albert Camus', 'Roman', 1942),
    @(6, 'Le Problème à trois corps', 'Liu Cixin', 'Science-fiction', 2008),
    @(7, 'Les Fourmis', 'Bernard Werber', 'Roman', 1991),
    @(8, 'Klara et le Soleil', 'Kazuo Ishiguro', 'Roman', 2021)
)
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("    <main>`n        <h1>Le catalogue</h1>`n        <p class=`"intro`">Retrouvez tous les livres de la médiathèque. Pour en réserver un, adressez-vous à l'accueil.</p>`n`n")
[void]$sb.Append("        <table>`n            <caption>Les livres de la médiathèque</caption>`n            <thead>`n                <tr>`n")
foreach ($e in @('N°', 'Titre', 'Auteur', 'Genre', 'Année')) { [void]$sb.Append("                    <th>$e</th>`n") }
[void]$sb.Append("                </tr>`n            </thead>`n            <tbody>`n")
foreach ($l in $livres) {
    [void]$sb.Append("                <tr>`n")
    foreach ($c in $l) { [void]$sb.Append("                    <td>$c</td>`n") }
    [void]$sb.Append("                </tr>`n")
}
[void]$sb.Append("            </tbody>`n        </table>`n    </main>")
$catalogue = $agenda.Substring(0, $debutMain) + $sb.ToString() + $agenda.Substring($finMain)
$catalogue = Remplacer $catalogue '<title>Médiathèque de Colmar - Agenda</title>' '<title>Médiathèque de Colmar - Catalogue</title>'
Ecrire 'catalogue.html' $catalogue

$t = Lire 'infos.html'
$debut = $t.IndexOf('            <ul>', $t.IndexOf('<h2>Horaires</h2>'))
$fin = $t.IndexOf('            </ul>', $debut) + '            </ul>'.Length
$horaires = @"
            <table>
                <caption>Les horaires d'ouverture</caption>
                <thead>
                    <tr>
                        <th>Jour</th>
                        <th>Matin</th>
                        <th>Après-midi</th>
                    </tr>
                </thead>
                <tbody>
                    <tr>
                        <th>Lundi</th>
                        <td colspan="2">Fermée</td>
                    </tr>
                    <tr>
                        <th>Mardi</th>
                        <td>Fermée</td>
                        <td>13 h - 19 h</td>
                    </tr>
                    <tr>
                        <th>Mercredi</th>
                        <td colspan="2">10 h - 18 h</td>
                    </tr>
                    <tr>
                        <th>Jeudi</th>
                        <td>Fermée</td>
                        <td>13 h - 19 h</td>
                    </tr>
                    <tr>
                        <th>Vendredi</th>
                        <td>Fermée</td>
                        <td>13 h - 19 h</td>
                    </tr>
                    <tr>
                        <th>Samedi</th>
                        <td colspan="2">10 h - 18 h</td>
                    </tr>
                    <tr>
                        <th>Dimanche</th>
                        <td colspan="2">Fermée</td>
                    </tr>
                </tbody>
            </table>
"@
$t = $t.Substring(0, $debut) + $horaires.Replace("`r`n", "`n") + $t.Substring($fin)
$debut = $t.IndexOf('            <ul>', $t.IndexOf('<h2>Tarifs</h2>'))
$finP = $t.IndexOf('</p>', $t.IndexOf('Chaque carte permet')) + 4
$tarifs = @"
            <table>
                <caption>Les formules d'abonnement</caption>
                <thead>
                    <tr>
                        <th>Formule</th>
                        <th>Pour qui ?</th>
                        <th>Tarif annuel</th>
                        <th>Avec la carte</th>
                    </tr>
                </thead>
                <tbody>
                    <tr>
                        <th>Jeune</th>
                        <td>Moins de 26 ans</td>
                        <td>15 €</td>
                        <td rowspan="3">8 documents pendant 3 semaines</td>
                    </tr>
                    <tr>
                        <th>Adulte</th>
                        <td>À partir de 26 ans</td>
                        <td>25 €</td>
                    </tr>
                    <tr>
                        <th>Famille</th>
                        <td>Toutes les personnes d'un même foyer</td>
                        <td>40 €</td>
                    </tr>
                </tbody>
            </table>
"@
$t = $t.Substring(0, $debut) + $tarifs.Replace("`r`n", "`n") + $t.Substring($finP)
Ecrire 'infos.html' $t

# --- TP 2 (rappel) et TP 5 : couverture, feuille de style, classes, identifiant ---
$couverture = @"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 600" width="400" height="600">
  <rect width="400" height="600" fill="#C8642B"/>
  <circle cx="300" cy="140" r="70" fill="#F2C14E"/>
  <path d="M0 420 Q100 360 200 420 T400 420 L400 600 L0 600 Z" fill="#8C3B12"/>
  <text x="200" y="300" font-family="Georgia, serif" font-size="64" text-anchor="middle" fill="#FFFFFF">DUNE</text>
  <text x="200" y="350" font-family="Arial, sans-serif" font-size="22" text-anchor="middle" fill="#FFFFFF">Frank Herbert</text>
</svg>
"@
Ecrire 'images/couverture-dune.svg' $couverture.Replace("`r`n", "`n")

foreach ($rel in @('index.html', 'infos.html', 'agenda.html', 'catalogue.html')) {
    $t = Lire $rel
    $t = [regex]::Replace($t, '(</title>\n)', "`$1    <link rel=`"stylesheet`" href=`"css/style.css`">`n")
    Ecrire $rel $t
}
$t = Lire 'index.html'
$t = Remplacer $t '<p>Livres, BD, mangas' '<p class="intro">Livres, BD, mangas'
Ecrire 'index.html' $t
$t = Lire 'agenda.html'
$t = Remplacer $t '<p>Toutes nos animations' '<p class="intro">Toutes nos animations'
$t = Remplacer $t '<p><strong>Attention : places limitées à 12 joueurs !</strong></p>' '<p class="alerte"><strong>Attention : places limitées à 12 joueurs !</strong></p>'
Ecrire 'agenda.html' $t

$rel = 'coups-de-coeur/mon-coup-de-coeur.html'
$t = Lire $rel
$t = [regex]::Replace($t, '(</title>\n)', "`$1    <link rel=`"stylesheet`" href=`"../css/style.css`">`n")
$t = Remplacer $t "<title>Mon coup de cœur - Titre de l'œuvre</title>" '<title>Mon coup de cœur - Dune</title>'
$t = Remplacer $t "<h1>Mon coup de cœur : titre de l'œuvre</h1>" ("<h1 id=`"titre-oeuvre`">Mon coup de cœur : Dune</h1>`n`n        <img src=`"../images/couverture-dune.svg`" alt=`"Couverture du roman Dune : un désert orange sous deux soleils`" width=`"300`">")
$t = Remplacer $t '<p>Résumez l''histoire en quelques lignes, sans spoiler la fin.</p>' '<p>Sur la planète désertique Arrakis, le jeune <strong>Paul Atréides</strong> découvre une épice convoitée par tout l''empire. Trahi, il doit survivre parmi les <em>Fremen</em>, le peuple du désert.</p>'
$t = Remplacer $t '<li>Auteur : à compléter</li>' '<li>Auteur : Frank Herbert</li>'
$t = Remplacer $t '<li>Genre : à compléter</li>' '<li>Genre : science-fiction</li>'
$t = Remplacer $t '<li>Année de parution : à compléter</li>' '<li>Année de parution : 1965</li>'
$t = Remplacer $t '<li>Première raison</li>' '<li>Un univers immense et cohérent</li>'
$t = Remplacer $t '<li>Deuxième raison</li>' '<li>Des personnages complexes</li>'
$t = Remplacer $t '<li>Troisième raison</li>' '<li>Une réflexion sur l''écologie</li>'
$t = Remplacer $t '<p><a href="../index.html">Retour à l''accueil</a></p>' ('<p>Pour en savoir plus : <a href="https://fr.wikipedia.org/wiki/Dune_(roman)">Dune sur Wikipédia</a></p>' + "`n`n" + '        <p><a href="../index.html" class="bouton">Retour à l''accueil</a></p>')
Ecrire $rel $t

$css = @"
body {
    background-color: #F7F8FC;
    color: #1A1A2E;
    font-family: Arial, Helvetica, sans-serif;
}

h1, h2, h3 {
    font-family: Georgia, "Times New Roman", serif;
}

h1 {
    color: #1E2D78;
    font-size: 36px;
}

h2 {
    color: #3748A0;
}

h3 {
    color: #B86E18;
}

a {
    color: #3748A0;
}

footer {
    color: #5A6072;
    font-size: 14px;
    text-align: center;
}

th {
    background-color: #EEF1FB;
}

table {
    border-collapse: collapse;
}

th, td {
    border: 1px solid #555555;
    padding: 6px 12px;
}

.intro {
    color: #B86E18;
    font-size: 20px;
    font-style: italic;
}

.alerte {
    color: #C0392B;
}

#titre-oeuvre {
    color: #C8642B;
}

article {
    background-color: white;
    border: 2px solid #3748A0;
    padding: 20px;
    margin-bottom: 24px;
}

section {
    max-width: 800px;
    background-color: white;
    border: 1px solid #C8CCD4;
    padding: 20px;
    margin-bottom: 24px;
    box-sizing: border-box;
}

.bouton {
    background-color: #3748A0;
    color: white;
    padding: 12px 24px;
    margin-top: 20px;
    text-decoration: none;
    display: inline-block;
}
"@
Ecrire 'css/style.css' $css.Replace("`r`n", "`n")
Write-Host "Fixture fin TP6 : $Destination"
