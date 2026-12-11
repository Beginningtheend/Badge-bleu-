# ShadowTP - Charger.ps1 : importe les modules du moteur (ordre des dependances).
# Les modules s'appellent entre eux : ils sont importes dans la portee globale.
$ordre = @('Commun', 'Html', 'Css', 'Consignes', 'Valeurs', 'Projet', 'Resolveur', 'Interpreteur', 'Executeur', 'Connaissances', 'Word', 'Navigateur', 'Verification', 'Rapport')
foreach ($m in $ordre) {
    $chemin = Join-Path $PSScriptRoot ($m + '.psm1')
    if (Test-Path -LiteralPath $chemin) { Import-Module $chemin -Global -Force -DisableNameChecking }
}
Set-DossierRegles (Join-Path (Split-Path $PSScriptRoot -Parent) 'Regles')
