# CrossOver GPTK

> [English version](README.md)

Une petite app Mac qui met le D3DMetal le plus récent d'Apple, tiré du Game Porting Toolkit, dans [CrossOver](https://www.codeweavers.com/crossover), et le remet après les mises à jour de CrossOver.

- **Vous prévient quand une version sort**, et vous amène à la page de téléchargement d'Apple.
- **Trouve le téléchargement** dans votre dossier Téléchargements, ou déposez l'image disque d'Apple sur la fenêtre.
- **Installe la version de votre choix**, et revient à celle fournie avec CrossOver.
- **Sûre :** seuls les fichiers signés par Apple sont utilisés, et CrossOver a toujours un D3DMetal complet, même si quelque chose échoue en chemin.
- **Garder GPTK dans CrossOver** s'occupe de tout en arrière-plan, une fois CrossOver fermé.

Le Game Porting Toolkit n'est pas inclus : téléchargez « Evaluation environment for Windows games » chez [Apple](https://developer.apple.com/download/all/?q=Game%20Porting%20Toolkit) avec un compte développeur gratuit.

Apple n'a pas de flux public pour ces versions : l'app demande donc à [mac-emu.net](https://mac-emu.net/utilitaires/game-porting-toolkit) une fois par jour le numéro de la plus récente. Rien sur vous ni sur votre Mac n'est envoyé, aucun fichier ne vient de là, et les réglages permettent de l'arrêter.

macOS demande deux autorisations : Téléchargements, pour trouver les nouvelles versions, et Gestion des apps, pour modifier CrossOver.

## Compiler

macOS 26 et Swift 6.2 : `./build.sh --open`

Sans lien avec Apple ni CodeWeavers. Licence MIT.
