@{
    "GET /"           = { New-Result @{ status = "ok" } }
    "GET /api/health" = { New-Result @{ status = "ok" } }
}