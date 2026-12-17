@{
    "GET /api/processes" = { New-Result (Get-Cached apps 2 { Get-TopApps }) }

    "GET /api/processes/tree" = {
        param($req)
        $name = $req.QueryString["name"]; $id = $req.QueryString["pid"]
        if (-not $name -and -not $id) { return New-Result @{ error = "Add ?name= or ?pid=" } 400 }
        New-Result @{ plan = @(Get-KillPlan $name $id) }
    }

    "POST /api/processes/kill" = {
        param($req)
        $body = [IO.StreamReader]::new($req.InputStream, $req.ContentEncoding).ReadToEnd() | ConvertFrom-Json
        if (-not $body.names -and -not $body.pids) { return New-Result @{ error = "Send names or pids" } 400 }
        $results = @(Stop-AppTree $body.names $body.pids)
        $script:Cache.Remove('apps')
        New-Result @{ results = $results }
    }
}