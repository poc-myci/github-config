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

## The signing key in AWS

`aws/` has the key of the GitHub App `poc-myci-promoter`, in AWS KMS, and the role that may sign with it. Only a job that `release.yml` on `stable` of `delivery` defines gets the role, in any repo of the organization. [The design](https://github.com/poc-myci/delivery/blob/main/docs/cross-repo-trust.md) explains why. It has a state of its own:

```sh
cd aws
terraform init -backend-config="path=$HOME/.local/state/poc-myci/aws.tfstate"
terraform plan -out=change.tfplan # read it before applying
terraform apply change.tfplan
./import-key.sh "$(terraform output -raw key_id)" ~/Downloads/poc-myci-promoter.pem # once, with a new key of the App
```

Delete the file after the import. KMS cannot give the key back. For a new key, make a new key in KMS too, because AWS does not let another key take the place of an imported one.
