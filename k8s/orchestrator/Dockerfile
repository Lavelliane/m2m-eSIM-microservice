FROM python:3.11-slim

WORKDIR /app

# Install Kubernetes Python client and aiohttp
RUN pip install --no-cache-dir \
    kubernetes==28.1.0 \
    aiohttp==3.9.5

# Copy orchestrator script
COPY fleet_orchestrator.py /app/

# Make executable
RUN chmod +x /app/fleet_orchestrator.py

# Default command
CMD ["python3", "/app/fleet_orchestrator.py"]
