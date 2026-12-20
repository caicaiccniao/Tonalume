console.error("MAIN START");
const { app } = require("electron");
app.whenReady().then(() => { console.error("READY"); app.quit(); });
