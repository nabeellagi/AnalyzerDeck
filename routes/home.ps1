@{
    "GET /" = {
        param($req, $res)
        return @{
            StatusCode = 200
            ContentType = "application/json; charset=utf-8"
            Body = (@{  status = "ok"   } | ConvertTo-Json -Compress)
        }
    }
}