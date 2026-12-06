import http from "node:http";
const users = { "Bearer tokA": "acct-a", "Bearer tokB": "acct-b" };
http
  .createServer((req, res) => {
    const id = users[req.headers.authorization];
    if (req.url === "/themes/api/identity/api/me" && id) {
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ user: { id, username: id } }));
    } else {
      res.writeHead(401);
      res.end("{}");
    }
  })
  .listen(8799);
