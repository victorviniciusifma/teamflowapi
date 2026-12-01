# scripts/deploy.ps1
param(
    [Parameter(Position=0)]
    [ValidateSet("dev", "prod")]
    [string]$Environment = "prod",
    
    [Parameter()]
    [switch]$MigrateOnly,
    
    [Parameter()]
    [switch]$Down
)

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "TeamFlow API Deployment Script" -ForegroundColor Cyan
Write-Host "Environment: $Environment" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# Set compose file based on environment
if ($Environment -eq "dev") {
    $ComposeFile = "docker-compose.dev.yml"
    $EnvFile = ".env.dev"
} else {
    $ComposeFile = "docker-compose.yml"
    $EnvFile = ".env"
}

# Check if .env file exists
if (-not (Test-Path $EnvFile) -and $Environment -eq "prod") {
    Write-Host "⚠️  Warning: $EnvFile not found!" -ForegroundColor Yellow
    Write-Host "Creating from .env.example..." -ForegroundColor Yellow
    
    if (Test-Path ".env.example") {
        Copy-Item ".env.example" $EnvFile
        Write-Host "✅ Created $EnvFile - Please edit it with your credentials!" -ForegroundColor Green
        Write-Host "Press any key to continue after editing..." -ForegroundColor Yellow
        pause
    } else {
        Write-Host "❌ .env.example not found! Cannot proceed." -ForegroundColor Red
        exit 1
    }
}

# Stop containers if requested
if ($Down) {
    Write-Host "Stopping containers..." -ForegroundColor Yellow
    docker compose -f $ComposeFile down
    Write-Host "✅ Containers stopped and removed" -ForegroundColor Green
    exit 0
}

# Migrate only mode
if ($MigrateOnly) {
    Write-Host "Running migrations only..." -ForegroundColor Yellow
    docker compose -f $ComposeFile --profile migrate run --rm migrate
    if ($LASTEXITCODE -eq 0) {
        Write-Host "✅ Migrations completed successfully!" -ForegroundColor Green
    } else {
        Write-Host "❌ Migrations failed!" -ForegroundColor Red
        exit 1
    }
    exit 0
}

# Full deployment
try {
    Write-Host "Step 1: Building Docker images..." -ForegroundColor Yellow
    docker compose -f $ComposeFile build --no-cache
    
    if ($Environment -eq "prod") {
        Write-Host "Step 2: Running migrations..." -ForegroundColor Yellow
        docker compose -f $ComposeFile --profile migrate run --rm migrate
        if ($LASTEXITCODE -ne 0) {
            throw "Migrations failed!"
        }
    }
    
    Write-Host "Step 3: Starting services..." -ForegroundColor Yellow
    docker compose -f $ComposeFile up -d
    
    Write-Host "Step 4: Checking health..." -ForegroundColor Yellow
    Start-Sleep -Seconds 5
    
    # Check if API is healthy
    $maxRetries = 10
    $retryCount = 0
    $healthy = $false
    
    while ($retryCount -lt $maxRetries -and -not $healthy) {
        try {
            $response = Invoke-WebRequest -Uri "http://localhost:3000/health" -Method Get -UseBasicParsing -TimeoutSec 2
            if ($response.StatusCode -eq 200) {
                $healthy = $true
                Write-Host "✅ API is healthy!" -ForegroundColor Green
            }
        } catch {
            Write-Host "Waiting for API to be ready... ($retryCount/$maxRetries)" -ForegroundColor Yellow
            Start-Sleep -Seconds 2
            $retryCount++
        }
    }
    
    if (-not $healthy) {
        Write-Host "⚠️  API health check timed out. Check logs with: docker compose logs api" -ForegroundColor Yellow
    }
    
    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "✅ Deployment completed successfully!" -ForegroundColor Green
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "API is running at: http://localhost:3000" -ForegroundColor Cyan
    Write-Host "API Health: http://localhost:3000/health" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Useful commands:" -ForegroundColor White
    Write-Host "  View logs: docker compose -f $ComposeFile logs -f" -ForegroundColor Gray
    Write-Host "  Stop all: docker compose -f $ComposeFile down" -ForegroundColor Gray
    Write-Host "  Rebuild: docker compose -f $ComposeFile up -d --build" -ForegroundColor Gray
    Write-Host ""
    
} catch {
    Write-Host "❌ Deployment failed: $_" -ForegroundColor Red
    exit 1
}