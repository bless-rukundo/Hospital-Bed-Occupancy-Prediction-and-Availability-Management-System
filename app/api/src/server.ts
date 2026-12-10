// HBOPAMS API server. Start with:  npm run dev
import express, { type NextFunction, type Request, type Response } from "express";
import cors from "cors";
import { openPool } from "./db.js";
import { publicReads, reads } from "./reads.js";
import { auth, me, requireLogin } from "./auth.js";
import { actions } from "./actions.js";
import { chat } from "./chat.js";
import { AiError } from "./ai.js";

const app = express();
app.use(cors({ origin: "http://localhost:5173" }));   // the React dev server
app.use(express.json());

app.get("/api/health", (_req, res) => {
  res.json({ status: "ok" });
});
// Open to everyone: login and the totals shown on the start page and the findings dashboard.
app.use("/api", auth);
app.use("/api", publicReads);
// Everything below needs a valid login (see auth.ts).
app.use("/api", requireLogin);
app.use("/api", me);
app.use("/api", reads);
app.use("/api", actions);
app.use("/api", chat);

// Errors: Oracle messages are sent to the web app unchanged, so the user sees the real rule,
// e.g. "ORA-20020: Access denied: this user account is inactive."
// Business-rule errors (ORA-20xxx) and constraint errors are the user's mistake -> 400.
app.use((error: Error & { errorNum?: number }, _req: Request, res: Response, _next: NextFunction) => {
  // Chatbot: the AI service could not be reached, refused the key, or hit its free limit.
  if (error instanceof AiError) {
    console.error(error.message);
    res.status(error.status).json({ error: error.message });
    return;
  }
  const message = error.message.split("\n")[0];
  const userError = error.errorNum !== undefined && (error.errorNum >= 20000 || error.errorNum === 2290
    || error.errorNum === 1 || error.errorNum === 1400 || error.errorNum === 1843 || error.errorNum === 1861);
  if (!userError) console.error(error);
  res.status(userError ? 400 : 500).json({ error: message });
});

const port = Number(process.env.PORT ?? 4000);
await openPool();
app.listen(port, () => {
  console.log(`HBOPAMS API listening on http://localhost:${port}`);
});
