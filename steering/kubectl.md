# kubectl

## Scope

- Applies to every agent that runs `kubectl`, `helm`, or `flux` against a cluster.
- Agent prompts can narrow these rules.

## Kubeconfig

- Bare `kubectl` reads `~/.kube/config`, which doesn't exist here, so it shows no contexts and looks like an auth failure. It is not one.
- Always start the command with the literal prefix `KUBECONFIG=/Users/asanford/.kube/config-eks `: `KUBECONFIG=/Users/asanford/.kube/config-eks kubectl --context <context> ...`. The same applies to `helm` and `flux`.
- Write the path out. The read-only agents' shell rules allow only this exact prefix and refuse `$HOME`, any other `KUBECONFIG=` value, and `--kubeconfig`.
- Never read the kubeconfig file itself. Run the command and read its output.
- Don't ask the user to run a `kubectl` command until you have run it with `KUBECONFIG` set and it failed. Quote the exact error when you do ask.

## Contexts

- The context form is `<account>@<role>/<cluster>/<namespace>`.
- `kubectl config get-contexts` lists only the contexts the config holds. Use a `--context` that names the namespace you need.
- Contexts for prod clusters follow the repo's own rules: read-only commands only unless the user says otherwise.

## Exec

- `kubectl exec` is allowed in nonprod contexts for read-only inspection (`test`, `reviewer`, `sre-investigator`, `support-investigator`). Never in prod or prep, never with `-it`, and never to write, delete, or change data.
- Use one plain command after `--`: `KUBECONFIG=/Users/asanford/.kube/config-eks kubectl --context <ctx> [-n <ns>] exec <pod> [-c <container>] -- <command>`.
