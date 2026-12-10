FROM python:3.11-slim

# Hugging Face Spaces runs containers as UID 1000
RUN useradd -m -u 1000 user
USER user
ENV HOME=/home/user \
    PATH=/home/user/.local/bin:$PATH \
    PYTHONUNBUFFERED=1

WORKDIR /home/user/app

COPY --chown=user:user requirements.txt .
RUN pip install --no-cache-dir --user -r requirements.txt

COPY --chown=user:user app ./app
COPY --chown=user:user static_web.tar.gz ./static_web.tar.gz
RUN mkdir -p static_web && tar -xzf static_web.tar.gz -C static_web && rm static_web.tar.gz

ENV SQLITE_DB_PATH=/home/user/app/virtual_mum.db \
    GEMINI_CHAT_MODEL=gemini-3.5-flash-lite \
    GEMINI_EMBEDDING_MODEL=gemini-embedding-001

EXPOSE 7860

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "7860"]
