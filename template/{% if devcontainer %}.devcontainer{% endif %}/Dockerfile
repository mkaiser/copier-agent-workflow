# Devcontainer image of the copier-agent-workflow skeleton (written once; the project owns it).
# Node 22 (Backlog.md, llmwiki, agent CLIs) + Python 3 + git; a non-root sudo user "user".
# Tools from the internet are installed after the start by .agents/tools/setup.sh.
FROM node:22-bookworm-slim

ARG USERNAME=user
ARG USER_UID=1000
ARG USER_GID=1000

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl git sudo less procps jq \
        python3 python3-venv python3-pip locales \
    && rm -rf /var/lib/apt/lists/*

# en_US.UTF-8: VS Code passes the host's LANG into the container; the slim image has only C.UTF-8.
RUN sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8

# The base image's "node" user holds UID/GID 1000 - remove it first.
RUN userdel -r node \
    && groupadd --gid ${USER_GID} ${USERNAME} \
    && useradd --uid ${USER_UID} --gid ${USER_GID} -m -s /bin/bash ${USERNAME} \
    && echo "${USERNAME} ALL=(root) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} \
    && chmod 0440 /etc/sudoers.d/${USERNAME}

USER ${USERNAME}
WORKDIR /home/${USERNAME}
ENV PATH="/home/${USERNAME}/.local/bin:${PATH}"
# Created as user, so the VS Code server can install itself into it.
RUN mkdir -p /home/${USERNAME}/.vscode-server
