# Adopts the workflow files that were made by hand. Deleted after the apply.
import {
  for_each = toset(["sample-app", "hostile-app"])
  to       = github_repository_file.verify[each.key]
  id       = "${each.key}:.github/workflows/verify.yml:main"
}

import {
  for_each = toset(["sample-app", "hostile-app"])
  to       = github_repository_file.delivery[each.key]
  id       = "${each.key}:.github/workflows/delivery.yml:main"
}
