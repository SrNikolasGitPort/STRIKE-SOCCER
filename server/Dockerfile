FROM python:3.12-slim
WORKDIR /app
COPY strike_server.py relay.py mailer.py ./
RUN useradd -r -u 10001 app && mkdir -p /data && chown app /data
ENV PORT=8080 DATA_DIR=/data
VOLUME /data
EXPOSE 8080
CMD ["python3", "strike_server.py"]
