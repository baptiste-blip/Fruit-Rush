# ZYLA Fruit Rush

Mini-jeu du kick-off Spadel, intégré à l'app Spadel Flow in Motion.

Le jeu tient en un seul fichier (`index.html`), hébergé gratuitement avec **GitHub Pages**. Le classement partagé est stocké dans une petite base de données gratuite chez **Supabase**, car GitHub Pages ne peut pas stocker de scores. Compte environ 20 minutes, sans rien installer.

Contenu du dossier :

- `index.html` : le jeu
- `supabase.sql` : le script qui crée le classement
- `README.md` : ce guide
- `.nojekyll` : un fichier vide qui demande à GitHub de servir le site tel quel

---

## Étape 1 : créer la base du classement (Supabase)

1. Crée un compte gratuit sur **supabase.com**, puis clique sur **New project**.
   - Nom : `zyla-fruit-rush`
   - Région : **West EU (Paris)** ou **Central EU (Frankfurt)**
   - Choisis un mot de passe de base de données et garde-le de côté (il ne sert pas au jeu).
2. Une fois le projet prêt, ouvre **SQL Editor** dans le menu de gauche, puis **New query**.
3. Copie tout le contenu de `supabase.sql`, colle-le, puis clique sur **Run**. Le message « Success » doit s'afficher.
4. Va dans **Project Settings > API** (ou **Settings > API Keys**) et note deux choses :
   - **Project URL**, du type `https://abcdefgh.supabase.co`
   - la clé publique : **Publishable key** (`sb_publishable_…`) ou, sur les anciens projets, **anon public** (`eyJ…`).
   - Ne prends **jamais** la clé « secret » ou « service_role ».

## Étape 2 : brancher le jeu sur la base

Envoie-moi l'adresse du projet et la clé publique : je les mets dans `index.html`. La clé publique est faite pour être visible dans un site web, il n'y a pas de risque à la partager.

Pour le faire toi-même : ouvre `index.html` dans un éditeur de texte, cherche ces deux lignes vers le bas du fichier, colle tes valeurs entre les apostrophes et enregistre.

```js
const SUPABASE_URL = 'https://abcdefgh.supabase.co';
const SUPABASE_ANON_KEY = 'sb_publishable_xxxxxxxxxxxxxxxx';
```

Tant que ces deux lignes sont vides, le jeu marche, mais chaque score reste sur le téléphone du joueur.

## Étape 3 : mettre le site en ligne (GitHub Pages)

1. Sur **github.com**, clique sur **New repository**. Nom : `zyla-fruit-rush`. Choisis **Public** (GitHub Pages gratuit ne fonctionne qu'avec un dépôt public). Clique sur **Create repository**.
2. Sur la page du dépôt vide, clique sur **uploading an existing file**. Glisse `index.html`, `supabase.sql`, `README.md` et `.nojekyll`, puis clique sur **Commit changes**.
   Sur Mac, `.nojekyll` est caché : appuie sur Cmd + Maj + . dans le Finder pour l'afficher. Ce fichier n'est pas indispensable.
3. Va dans **Settings > Pages**. Sous « Build and deployment », choisis **Deploy from a branch**, puis la branche **main** et le dossier **/ (root)**. Clique sur **Save**.
4. Au bout d'une ou deux minutes, l'adresse du jeu s'affiche en haut de cette page : `https://<ton-pseudo>.github.io/zyla-fruit-rush/`.
5. Pour publier une nouvelle version : ouvre `index.html` dans le dépôt, clique sur **Add file > Upload files**, glisse le nouveau fichier, puis **Commit changes**. Le site se met à jour en une ou deux minutes.

## Étape 4 : intégrer le jeu dans l'app Spadel Flow in Motion

Le lien à donner à l'équipe qui gère l'app, c'est l'adresse GitHub Pages, par exemple `https://<ton-pseudo>.github.io/zyla-fruit-rush/`.

- **Le plus simple** : un bouton ou une tuile dans l'app qui ouvre ce lien. Si l'app le permet, choisis une ouverture dans l'app (« webview ») plutôt que dans le navigateur.
- **Si l'app intègre des pages web dans un cadre (iframe)** :

  ```html
  <iframe src="https://<ton-pseudo>.github.io/zyla-fruit-rush/" style="width:100%;height:100%;border:0" allow="vibrate"></iframe>
  ```

- **Pré-remplir le nom du joueur** (optionnel) : si l'app connaît le prénom et le nom de la personne, elle peut les ajouter au lien. Le joueur n'a alors plus qu'à appuyer sur « Jouer ».
  `https://<ton-pseudo>.github.io/zyla-fruit-rush/?prenom=Camille&nom=Durand`
- **Classement complet** : il est accessible depuis l'accueil du jeu (« Classement complet »), ou directement à l'adresse `…/#classement`.

### Règles du jeu

- **10 essais par heure** par personne. Les essais reviennent 1 heure après le premier essai de la série. Seul le meilleur score compte.
- **Fin du jeu : vendredi 11 décembre à 10h30** (heure de Bruxelles). Un compte à rebours s'affiche sur l'accueil. À 10h30, on ne peut plus lancer de partie : le bouton affiche « Jeu terminé » et la base refuse les nouvelles parties. Une partie déjà commencée à 10h29 peut se terminer et compte.
- **Remettre à zéro avant l'ouverture** (pour effacer vos scores de test) : dans Supabase > SQL Editor, lance :

  ```sql
  delete from public.zyla_players;
  ```

- **Attention** : sur l'offre gratuite, Supabase met un projet en pause après 7 jours sans activité. Si tu as créé le projet plus d'une semaine avant, ouvre-le la veille et clique sur **Restore** s'il est en pause. Fais ensuite une partie de test.

### Cas particuliers

- *« Ce prénom et ce nom sont déjà utilisés sur un autre téléphone »* : chaque nom est lié au téléphone de sa première partie. Si quelqu'un a vraiment changé de téléphone, lance dans le SQL Editor (cela efface son score) :

  ```sql
  delete from public.zyla_players where name_key = public.zyla_name_key('Prénom', 'Nom');
  ```

- **Rendre ses essais à quelqu'un tout de suite** (son meilleur score est gardé) :

  ```sql
  update public.zyla_players set tries = 0, window_start = null where name_key = public.zyla_name_key('Prénom', 'Nom');
  ```

- **Voir tout le classement** :

  ```sql
  select first, last, best, tries from public.zyla_players order by best desc;
  ```

- **Changer le nombre d'essais, la période ou l'heure de fin** : modifie `max_tries`, `window_minutes` ou `ends_at` dans `supabase.sql`, puis relance le script. Modifie aussi `MAX_TRIES` ou `END_AT` dans `index.html`, pour que l'affichage corresponde.

## Ce que le classement contrôle

- 10 essais maximum par heure, par téléphone et par nom.
- Aucune nouvelle partie après vendredi 11 décembre, 10h30.
- Un score n'est accepté que si la partie a duré au moins 85 secondes après son lancement, et une seule fois par partie.
- Les scores au-delà de 2 000 000 sont refusés.
- Personne ne peut lire ou modifier la base directement depuis le site.

Ces contrôles bloquent la triche facile. Une personne très technique pourrait encore envoyer un faux score plausible. Pour un lot à 300 €, vérifie l'écran de fin sur le téléphone du gagnant au moment de la remise.
