# CrossOver GPTK

> [English version](README.md)

Une petite app Mac qui met le D3DMetal le plus récent d'Apple, tiré du Game Porting Toolkit, dans [CrossOver](https://www.codeweavers.com/crossover), et le remet après les mises à jour de CrossOver.

- **Trouve les nouvelles versions** dans votre dossier Téléchargements, ou déposez l'image disque d'Apple sur la fenêtre.
- **Installe la version de votre choix**, et revient à celle fournie avec CrossOver.
- **Sûre :** seuls les fichiers signés par Apple sont utilisés, et CrossOver a toujours un D3DMetal complet, même si quelque chose échoue en chemin.
- **Garder GPTK dans CrossOver** s'occupe de tout en arrière-plan, une fois CrossOver fermé.

Le Game Porting Toolkit n'est pas inclus : téléchargez « Evaluation environment for Windows games » chez [Apple](https://developer.apple.com/download/all/?q=Game%20Porting%20Toolkit) avec un compte développeur gratuit.

macOS demande deux autorisations : Téléchargements, pour trouver les nouvelles versions, et Gestion des apps, pour modifier CrossOver.

## Compiler

macOS 26 et Swift 6.2 : `./build.sh --open`

Sans lien avec Apple ni CodeWeavers. Licence MIT.
