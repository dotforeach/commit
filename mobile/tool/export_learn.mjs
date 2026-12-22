// Exporta el contenido de "Aprende" de la web (artículos, quizzes, consejos) a assets/learn/learn.json.
// Uso (desde una carpeta con tsx instalado):  npx tsx export_learn.mjs <ruta-al-repo> <salida.json>
import fs from 'node:fs';
import path from 'node:path';
const root = process.argv[2];
const dir = path.join(root, 'frontend/src/app/features/learn');
const { ARTICLES } = await import(path.join(dir, 'articles.ts'));
const { QUIZZES } = await import(path.join(dir, 'quizzes.ts'));
const { TIPS } = await import(path.join(dir, 'tips.ts'));
const { TIP_ARTICLE, PLAN_ARTICLE } = await import(path.join(dir, 'links.ts'));
fs.writeFileSync(process.argv[3], JSON.stringify({ articles: ARTICLES, quizzes: QUIZZES, tips: TIPS, tipArticle: TIP_ARTICLE, planArticle: PLAN_ARTICLE }));
console.log(ARTICLES.length, 'artículos,', Object.keys(QUIZZES).length, 'quizzes');
