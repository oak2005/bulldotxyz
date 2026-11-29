param(
    [string]$RpcUrl = "https://base-sepolia-rpc.publicnode.com",
    [switch]$Broadcast
)

$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
$env:BASE_SEPOLIA_RPC_URL = $RpcUrl

Write-Host "Running Bulldotxyz End-to-End Demo Flow against Base Sepolia ($RpcUrl)..." -ForegroundColor Cyan

if ($Broadcast) {
    if (-not $env:DEPLOYER_PRIVATE_KEY) {
        throw "DEPLOYER_PRIVATE_KEY env var is required when passing -Broadcast."
    }
    forge script script/DemoFlow.s.sol:DemoFlowScript `
        --rpc-url $RpcUrl `
        --broadcast `
        -vvv
} else {
    forge script script/DemoFlow.s.sol:DemoFlowScript `
        --rpc-url $RpcUrl `
        -vvv
}
