# docker

## Scope

- Applies to every agent that runs `docker` against the local Colima daemon.
- Agent prompts can narrow these rules.

## Socket and config

- Bare `docker` fails here. It looks for `/var/run/docker.sock`, which doesn't exist, and reads `~/.docker`, which the sandbox blocks ("operation not permitted"). Neither is a daemon problem.
- Start every command with the literal prefix `DOCKER_CONFIG=/tmp/docker-config DOCKER_HOST=unix:///Users/asanford/.colima/default/docker.sock `: `DOCKER_CONFIG=/tmp/docker-config DOCKER_HOST=unix:///Users/asanford/.colima/default/docker.sock docker ps -a`.
- Run `mkdir -p /tmp/docker-config` first when the directory is missing. It is an empty config dir, so no credentials or contexts are read.
- Never read `~/.docker`. Run the command and read its output.
- Don't ask the user to run a `docker` command until you have run it with this prefix and it failed. Quote the exact error when you do ask.

## Daemon

- Colima has one profile, `default`. The contexts `colima` and `colima-rosetta` both point to its socket, so there is one daemon.
- `colima status` and `colima list` work without the prefix.

## Devcontainers

- Find a VS Code devcontainer's container with `docker ps -a --filter label=devcontainer.local_folder`. Its image is named `vsc-<project>-<hash>`.
- Read-only inspection only (`ps`, `images`, `inspect`, `logs`, `exec` with one plain read command). Don't remove, prune, rebuild, or stop containers or images without the user's yes.
