# 開発環境のイメージ：Godot 4.5.1（Linux 版を画面なしで使う）。
# テスト（tests/run_all.gd）と、通信対戦の専用サーバー（net/server_main.tscn）を動かす。使い方は docs/docker.md
# Godot は Docker が公式のリリースから取る。apt はつながりにくい回線のため、取り直しを多めにする

# 1. Godot を取り、公開されている SHA-512 で確かめて展開する
FROM busybox:1.37 AS godot
ARG GODOT_VERSION=4.5.1
ADD https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip /tmp/godot.zip
ADD https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/SHA512-SUMS.txt /tmp/SHA512-SUMS.txt
RUN set -eux; \
	cd /tmp; \
	f="Godot_v${GODOT_VERSION}-stable_linux.x86_64"; \
	sum="$(grep " ${f}.zip\$" SHA512-SUMS.txt | cut -d ' ' -f 1)"; \
	test -n "$sum"; \
	echo "${sum}  godot.zip" | sha512sum -c -; \
	unzip -q godot.zip; \
	mv "${f}" /tmp/godot; \
	chmod +x /tmp/godot

# 2. 動かすイメージ
FROM ubuntu:24.04
RUN apt-get -o Acquire::Retries=5 update \
	&& apt-get -o Acquire::Retries=5 install -y --no-install-recommends rsync \
	&& rm -rf /var/lib/apt/lists/*
COPY --from=godot /tmp/godot /usr/local/bin/godot
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh
WORKDIR /work
ENTRYPOINT ["entrypoint.sh"]
CMD ["test"]
