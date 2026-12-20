# github-config

The GitHub setup of the [delivery platform](https://github.com/poc-myci/delivery), in Terraform: the rules and environments of every repo, and the platform's own repos. [The plan](https://github.com/poc-myci/delivery/blob/main/docs/terraform-plan.md) explains what is managed here and what is not.

The apps come from `apps/apps.yaml` on the branch `stable` of `delivery`.

Whoever controls this repo can remove every safeguard of the platform. It is public, so it must never hold a secret, a state file or a saved plan.

## Apply a change

For now, by hand after the pull request is merged. You need a token for GitHub, and credentials for an administrator of the AWS account `poc-myci`, which holds the state:

```sh
export GITHUB_TOKEN=$(gh auth token)
export AWS_PROFILE=poc-myci # or whatever you call it. Another account is refused
terraform init
terraform plan -out=change.tfplan # read it before applying
terraform apply change.tfplan
```

Both states are in one S3 bucket, with a lock and with every earlier version. `aws/state.tf` makes the bucket.

## Change the README of `gitops`

Only the GitHub App `poc-myci-promoter` may change `main` there. For anything else, open it for a moment:

```sh
terraform apply -var open_gitops=true
# merge the pull request in gitops
terraform apply # closes it again
```

## The signing key in AWS

`aws/` has the key of the GitHub App `poc-myci-promoter`, in AWS KMS, and the role that may sign with it. Only a job that `release.yml` on `stable` of `delivery` defines gets the role, in any repo of the organization. [The design](https://github.com/poc-myci/delivery/blob/main/docs/cross-repo-trust.md) explains why. It has a state of its own:

```sh
cd aws
terraform init
terraform plan -out=change.tfplan # read it before applying
terraform apply change.tfplan
./import-key.sh "$(terraform output -raw key_id)" ~/Downloads/poc-myci-promoter.pem # once, with a new key of the App
```

Delete the file after the import. KMS cannot give the key back. For a new key, make a new key in KMS too, because AWS does not let another key take the place of an imported one.

## Alerts

`aws/alerts.tf` sends an alert when:

- something other than the role of `release.yml` uses the signing key, or tries to
- somebody changes IAM, KMS or CloudTrail in the account. `terraform apply` in `aws/` can cause this too
- the account costs more than 5 dollars in a month, or is on its way to more than 10

The first two arrive some ten minutes later. The repo is public, so it does not say who gets them. Subscribe by hand, and confirm the email:

```sh
aws sns subscribe --region eu-west-2 --topic-arn "$(terraform -chdir=aws output -raw alerts_topic)" --protocol email --notification-endpoint YOU@EXAMPLE.COM
```

`aws/check-signatures.sh` goes further. It checks that each signature of the last day belongs to a release that ran at that moment.
