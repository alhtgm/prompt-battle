# 操縦士の頭脳（llama.cpp の llama-server）を動かすイメージ。版は tools/fetch_llm.ps1 の Windows 版と同じ b12400（CPU で動く版）
# 配布元は公式（GitHub ggml-org/llama.cpp）。取ったものは SHA-256 で確かめる。モデルは起動のときに取る（docker/llm-entrypoint.sh）
FROM ubuntu:24.04
ARG LLAMA_BUILD=b12400
RUN apt-get -o Acquire::Retries=5 update \
	&& apt-get -o Acquire::Retries=5 install -y --no-install-recommends ca-certificates curl libgomp1 \
	&& rm -rf /var/lib/apt/lists/*
ADD --checksum=sha256:2fc619d367f6a6bed8a0d2436c25d33eab1b60167ccef4906147d7d3a6ad3020 \
	https://github.com/ggml-org/llama.cpp/releases/download/${LLAMA_BUILD}/llama-${LLAMA_BUILD}-bin-ubuntu-x64.tar.gz /tmp/llama.tar.gz
RUN set -eux; \
	mkdir -p /opt/llama; \
	tar -xzf /tmp/llama.tar.gz -C /opt/llama --strip-components=1; \
	rm /tmp/llama.tar.gz; \
	ln -s /opt/llama/llama-server /usr/local/bin/llama-server; \
	LD_LIBRARY_PATH=/opt/llama llama-server --version
ENV LD_LIBRARY_PATH=/opt/llama
COPY llm-entrypoint.sh /usr/local/bin/llm-entrypoint.sh
RUN chmod +x /usr/local/bin/llm-entrypoint.sh
WORKDIR /models
EXPOSE 8399
ENTRYPOINT ["llm-entrypoint.sh"]
