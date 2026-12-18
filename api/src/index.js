// Démarrage local / serveur classique. (Sur Vercel, c'est api/api/index.js qui est utilisé.)
import app from './app.js';

const port = Number(process.env.PORT) || 4000;
app.listen(port, () => console.log(`API prête sur http://localhost:${port}`));
