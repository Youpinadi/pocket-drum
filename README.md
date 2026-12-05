# Drum Beats

Séquenceur de batterie dans le navigateur, avec la partition (notation percussion VexFlow) générée en direct.

La boucle fait 4 mesures : la mesure de **groove** jouée 3 fois (écrite une seule fois entre barres de reprise),
puis une mesure de **break**. Le break occupe la deuxième moitié de la mesure 4 (le groove joue les temps 1–2)
ou la mesure entière ; il s'édite à la main ou se génère (🎲 / touche `G`) en combinant des fills connus. Une case de charleston passe de fermé à ouvert au 2e clic.

```bash
npm install
npm run dev      # http://localhost:3000
npm test         # tests unitaires (vitest)
npm run build    # typecheck + build de production
```

## Architecture

| Fichier | Rôle |
|---|---|
| `src/model.ts` | Modèle : instruments, mesure de 4 temps, subdivision par temps, morceau (groove ×3 + break), presets |
| `src/fill.ts` | Générateur de breaks : bibliothèque de fills connus (roulement, paradiddle, linéaire, triolets Bonham, sextolets RLRLFF, stabs 3-3-2…) combinés selon des règles musicales |
| `src/state.ts` | Reducer d'édition avec undo/redo + persistance `localStorage` |
| `src/audio.ts` | Kit de batterie échantillonné (Web Audio) : round-robin, humanisation, étouffement du charleston ouvert |
| `src/sequencer.ts` | Lecture précise (planification anticipée sur l'horloge audio) |
| `src/notation-layout.ts` | Règles de gravure : regroupe frappes/silences en valeurs lisibles |
| `src/notation.ts` | Rendu VexFlow (groove entre reprises ×3 + mesure de break ; 2 voix : mains hampes en haut, grosse caisse en bas) |
| `src/components/` | UI React : barre d'outils, partition, grille de pas |

## Sons

`public/samples/` contient des échantillons d'un vrai kit metal (MuldjordKit, CC BY 4.0) (voir `public/samples/CREDITS.md`).
Ils sont générés par `scripts/build-samples.mjs` : chaque coup additionne les micros de proximité, overheads et ambiances, avec un traitement EQ/compression façon metal.
