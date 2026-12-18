FROM python:3.14-slim
ENV PYTHONUNBUFFERED=1
WORKDIR /app
# Patch OS packages that have security fixes available
RUN apt-get update \
    && apt-get install -y --no-install-recommends --only-upgrade passwd login.defs \
    && rm -rf /var/lib/apt/lists/*
COPY requirements.txt .
# Install dependencies, then remove the package tooling: the app never needs it at runtime
RUN pip install --no-cache-dir -r requirements.txt \
    && pip uninstall -y pip setuptools wheel
COPY *.py ./
RUN useradd --no-create-home appuser
USER appuser
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
