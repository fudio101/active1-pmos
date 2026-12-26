---
name: deploy-app
description: Run an app or website on the Vsmart Active 1 phone server (vsmart-zangyapro) with Docker Compose - arm64 images, ports, data folders, limits, publishing. Use from the app's own repo.
---

# Deploy an app to the Active 1

`DEV` below is `bash ${CLAUDE_SKILL_DIR}/../../../dev.sh`. Machine facts: `docs/device.md` beside it. Who runs what, and how this
phone publishes sites: `private/notes.md` in the checkout named by `REPO` in `~/.config/active1/config`, if it exists.

1. **Check the room.** `DEV status`: free memory, disk, ports in use.
2. **Image.** `linux/arm64` only. Build on a computer or in CI when the build is heavy: the phone is slow, gets warm, and shares 3.6 GB of RAM.
3. **Place.** One folder per app, `~/apps/<name>` in the user's own home, holding the compose file, `.env` (mode 600) and data.
   Data goes into bind mounts there. The phone's backup covers `/home` and skips named volumes, `*.log` in `log/` and `logs/`, `node_modules`, `.next` and `.cache`.
4. **Compose.** `restart: unless-stopped` (power cuts happen), a `mem_limit`, `logging` with `max-size`, and a port from step 1 that is free.
   A custom bridge network needs `com.docker.network.bridge.name: docker-<short name>` (15 characters in all): the firewall only passes bridges named `docker*`.
   Databases stay on the app's own network with no published port.
5. **Start.** `docker compose up -d` in that folder, then check the container's health, its log, and one real request from outside the phone.
   Done when that request answers.
6. **Publish.** On the private network: `http://vsmart-zangyapro:<port>`. On the internet: through what `private/notes.md` describes; without
   notes, ask the user which tunnel or proxy to use.

What runs at backup time is started again after a reflash, from the same compose file, so leave running what should come back.
System changes (packages, Docker restart, reboot): the `operate` skill.
