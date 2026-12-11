locals {
  selected_azs = slice(
    sort(data.aws_availability_zones.available.names),
    0,
    var.availability_zone_count
  )

  subnet_layout = {
    for index, az in local.selected_azs :
    az => {
      az       = az
      app_cidr = cidrsubnet(var.vpc_cidr, 4, index)
      db_cidr  = cidrsubnet(var.vpc_cidr, 4, index + var.availability_zone_count)
    }
  }
}
