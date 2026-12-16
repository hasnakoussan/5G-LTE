FROM python:3.9-slim

ENV PYTHONUNBUFFERED=1

RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    python3-dev \
    libffi-dev \
    libssl-dev \
    libxml2-dev \
    libxslt1-dev \
    zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

# Install compatible legacy build dependencies
RUN python -m pip install --no-cache-dir \
    "pip==24.3.1" \
    "setuptools==67.6.1" \
    wheel \
    "pbr==5.11.1" \
    "eventlet==0.30.2"

# Install Ryu without an isolated build environment
RUN python -m pip install --no-cache-dir \
    --no-build-isolation \
    "ryu==4.34"

WORKDIR /app

COPY policies.py /app/policies.py

EXPOSE 6653 8080

CMD ["ryu-manager", \
     "--ofp-tcp-listen-port", "6653", \
     "--wsapi-host", "0.0.0.0", \
     "--wsapi-port", "8080", \
     "/app/policies.py"]
