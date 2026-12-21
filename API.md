# API

The Nightwish Servermanager has an HTTP API so that other apps, scripts, Home Assistant, Discord bots or your own website can read the status of your game servers and control them.

Available from version 1.12. The API is part of the free version.

## 1. Create an API key

In the web interface, click **API** at the top right (or in the Windows, Mac or iPhone app: **API keys**), enter a name such as `Home Assistant` and click **Create key**.

- The key looks like `nwk_…` and is shown **only once**. Copy it right away.
- A key belongs to your user and has **exactly your permissions**. A user who may only see Minecraft gets only Minecraft servers through the API.
- Tick **read only** for keys that should only read (dashboards, status displays). They cannot start, stop or send anything.
- Every user can create up to 20 keys. Admins see and can delete the keys of all users.
- The list shows when and from which address each key was last used. Delete a key as soon as you no longer need it, or if it may have leaked.
- Everything a key does is written to the action log as `user (API: key name)`.

## 2. Send the key

Send the key with every request in one of these headers:

```
Authorization: Bearer nwk_yourkey
X-Api-Key: nwk_yourkey
```

The base address is the address of your web interface, for example `http://localhost:8090` or `https://yourname.ddns.net`. Use HTTPS when you call the API over the internet.

## 3. Endpoints

All answers are JSON. Field names are English. Errors come back as `{"error": "..."}` with a matching HTTP status. Messages from the Servermanager itself (for example after a start) may be in German.

| Method | Path | What it does | Permission |
| --- | --- | --- | --- |
| GET | `/api/v1` | version, your user name, whether the key is read-only, list of endpoints | any |
| GET | `/api/v1/system` | CPU, RAM, drives and network of the host | any |
| GET | `/api/v1/servers` | all servers you may see, of all games | view the game |
| GET | `/api/v1/servers/{id}` | one server, with the players online | view the game |
| GET | `/api/v1/servers/{id}/history?hours=24` | player count over time (1 to 2160 hours) | view the game |
| POST | `/api/v1/servers/{id}/start` | start | control |
| POST | `/api/v1/servers/{id}/stop` | stop, body `{"minutes": 5}` = warning time for players (0 to 30, default 5) | control |
| POST | `/api/v1/servers/{id}/restart` | restart, body `{"minutes": 5}` | control |
| POST | `/api/v1/servers/{id}/save` | save the world | control |
| POST | `/api/v1/servers/{id}/backup` | create a backup | control |
| POST | `/api/v1/servers/{id}/update` | update the game server, body `{"minutes": 10}` for ARK | control |
| POST | `/api/v1/servers/{id}/message` | message to the players in the game, body `{"text": "Hello"}` (max. 300 characters) | send messages |
| POST | `/api/v1/servers/{id}/command` | console/RCON command, body `{"command": "listplayers"}`, answer in `response` | manage + control |

Always send a body with POST requests, at least `{}`. Requests without a body are rejected by Windows with status 411.

**Server ids:** ARK servers have the id `ark:` followed by the server name, for example `ark:Dragontopia`. URL-encode it in the path if it has spaces (`ark:The%20Island`). All other servers have a short id such as `mc1`. You find the ids in `GET /api/v1/servers`.

### Example: `GET /api/v1/servers`

```json
{
  "servers": [
    {
      "id": "ark:Dragontopia",
      "game": "ark",
      "name": "Dragontopia",
      "online": true,
      "players": 3,
      "maxPlayers": 70,
      "state": "online",
      "wanted": "on",
      "managed": true,
      "maintenance": false,
      "ramGB": 14.2,
      "cpu": 9.5,
      "onlineSince": "2026-12-21T06:00:12",
      "map": "Dragontopia",
      "version": "75.23",
      "port": 7777
    }
  ]
}
```

| Field | Meaning |
| --- | --- |
| `game` | `ark`, `minecraft`, `palworld`, `fs25`, `7d2d`, `subnautica`, `valheim`, `enshrouded`, `satisfactory`, `pz`, `vrising`, `conan`, `rust` |
| `state` | `online`, `offline`, or what the server is doing right now (starting, stopping, updating …) |
| `wanted` | `on` or `off`: whether the Servermanager keeps the server running |
| `maintenance` | maintenance mode is on |
| `playerList` | only in `GET /api/v1/servers/{id}`: `name`, for ARK also `since` and (with the players permission) `id` |

## 4. Examples

### curl

```bash
KEY=nwk_yourkey
URL=https://yourname.ddns.net

# all servers
curl -H "Authorization: Bearer $KEY" $URL/api/v1/servers

# restart a Minecraft server with 5 minutes warning
curl -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
     -d '{"minutes": 5}' $URL/api/v1/servers/mc1/restart

# message to all players on an ARK server
curl -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
     -d '{"text": "Restart in 10 minutes"}' "$URL/api/v1/servers/ark:Dragontopia/message"
```

### PowerShell

```powershell
$h = @{ Authorization = "Bearer nwk_yourkey" }
$url = "https://yourname.ddns.net"
(Invoke-RestMethod "$url/api/v1/servers" -Headers $h).servers | Format-Table name, game, online, players
Invoke-RestMethod "$url/api/v1/servers/mc1/start" -Method Post -Headers $h -Body "{}" -ContentType "application/json"
```

### Python

```python
import requests

URL = "https://yourname.ddns.net"
H = {"Authorization": "Bearer nwk_yourkey"}

for s in requests.get(f"{URL}/api/v1/servers", headers=H).json()["servers"]:
    print(f'{s["name"]:20} {s["game"]:12} {"online" if s["online"] else "offline":8} {s["players"]} players')

r = requests.post(f"{URL}/api/v1/servers/mc1/backup", headers=H, json={})
print(r.json())
```

### Home Assistant

A read-only key is enough for sensors. In `configuration.yaml`:

```yaml
rest:
  - resource: https://yourname.ddns.net/api/v1/servers
    headers:
      Authorization: Bearer nwk_yourkey
    scan_interval: 60
    sensor:
      - name: "Dragontopia players"
        value_template: >
          {{ (value_json.servers | selectattr('id', 'eq', 'ark:Dragontopia') | first).players }}
      - name: "Minecraft online"
        value_template: >
          {{ (value_json.servers | selectattr('id', 'eq', 'mc1') | first).online }}
```

For buttons that start or restart a server, use a key with control permission and a `rest_command`:

```yaml
rest_command:
  minecraft_restart:
    url: https://yourname.ddns.net/api/v1/servers/mc1/restart
    method: POST
    headers:
      Authorization: Bearer nwk_yourkey
    content_type: application/json
    payload: '{"minutes": 5}'
```

## 5. Security

- Treat a key like a password. Anyone with the key can do everything your user can do.
- Prefer read-only keys and give integrations their own user with only the games they need.
- Keys are stored only as a SHA-256 hash; the Servermanager cannot show a key again.
- After 10 wrong keys from the same address, that address is blocked for 15 minutes.
- A key cannot change passwords, two-factor sign-in, users or other API keys, and cannot open the web interface.
- The API does not send CORS headers, so a website in a browser cannot call it directly. Call it from a server, a script or an app.

## Other endpoints

The web interface and the apps use more endpoints under `/api/` (German names, for example `/api/status` or `/api/spiel/liste`). They also accept API keys, but they can change between versions. For your own integrations, use `/api/v1`: it stays compatible.

---

## Deutsch (Kurzfassung)

Mit der API können andere Apps, Skripte, Home Assistant oder ein Discord-Bot den Servermanager benutzen. In der Weboberfläche oben rechts auf **API** klicken, einen Namen eingeben und **Schlüssel erstellen**. Der Schlüssel (`nwk_…`) wird nur einmal angezeigt. Er hat genau die Rechte deines Benutzers, auf Wunsch nur zum Lesen. Mitschicken als Kopfzeile `Authorization: Bearer nwk_…`. Alle Server stehen unter `GET /api/v1/servers`, steuern geht mit `POST /api/v1/servers/{id}/start`, `stop`, `restart`, `save`, `backup`, `update`, `message` und `command`. Beispiele für curl, PowerShell, Python und Home Assistant stehen oben.
