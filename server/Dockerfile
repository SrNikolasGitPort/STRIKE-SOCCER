FROM python:3.12-slim
WORKDIR /app
COPY strike_server.py relay.py mailer.py ./
ENV PORT=8080 DATA_DIR=/data
VOLUME /data
EXPOSE 8080
CMD ["python3", "strike_server.py"]
