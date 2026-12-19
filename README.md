# github-config

The GitHub setup of the [delivery platform](https://github.com/poc-myci/delivery), in Terraform: the rules and environments of every repo, and the platform's own repos. [The plan](https://github.com/poc-myci/delivery/blob/main/docs/terraform-plan.md) explains what is managed here and what is not.

The apps come from `apps/apps.yaml` on the branch `stable` of `delivery`.

Whoever controls this repo can remove every safeguard of the platform. It is public, so it must never hold a secret, a state file or a saved plan.

## Apply a change

For now, by hand after the pull request is merged. The state is a local file outside the repo:

```sh
terraform init -backend-config="path=$HOME/.local/state/poc-myci/github-config.tfstate"
export GITHUB_TOKEN=$(gh auth token)
terraform plan -out=change.tfplan # read it before applying
terraform apply change.tfplan
```
