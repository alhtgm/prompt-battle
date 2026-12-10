# モデル作りのイメージ：Blender 5.2.3 LTS（画面なしで使う）と、Blender の外で画像をいじる Python（numpy・Pillow）
# art_source の *_blender.py などを `blender -b --python ...` で動かす。配布元は公式（download.blender.org）。SHA-256 で確かめる
# AI でモデルの形と色を作る部分（Hunyuan3D・Z-Image、torch を使うもの）は GPU のある Spark で動かすので、ここには入れない
FROM ubuntu:24.04
ARG BLENDER_VERSION=5.2.3
RUN apt-get -o Acquire::Retries=5 update \
	&& apt-get -o Acquire::Retries=5 install -y --no-install-recommends \
		ca-certificates xz-utils python3 python3-numpy python3-pil \
		libx11-6 libxi6 libxxf86vm1 libxfixes3 libxrender1 libxkbcommon0 libsm6 libice6 \
		libgl1 libegl1 libglu1-mesa libfontconfig1 libfreetype6 libdbus-1-3 libwayland-client0 libwayland-cursor0 libwayland-egl1 libdecor-0-0 \
	&& rm -rf /var/lib/apt/lists/*
ADD --checksum=sha256:78486c018b4443efe5e75ab54c290ed8c15abafd249b862c2c9ce2530a918eec \
	https://download.blender.org/release/Blender5.2/blender-${BLENDER_VERSION}-linux-x64.tar.xz /tmp/blender.tar.xz
RUN set -eux; \
	mkdir -p /opt/blender; \
	tar -xJf /tmp/blender.tar.xz -C /opt/blender --strip-components=1; \
	rm /tmp/blender.tar.xz; \
	ln -s /opt/blender/blender /usr/local/bin/blender; \
	blender -b --version | head -n 1
WORKDIR /project
ENTRYPOINT ["blender", "-b"]
CMD ["--version"]
