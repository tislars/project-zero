FROM debian:bookworm-slim

ARG GODOT_VERSION=4.8-stable
ARG GODOT_TEMPLATES=4.8.stable
ARG ANDROID_CMDLINE_TOOLS=17093898
# From Google's SDK index (dl.google.com/android/repository/repository2-3.xml), the same source sdkmanager verifies against.
ARG ANDROID_CMDLINE_TOOLS_SHA1=004febf4fc1c08a429c3a8bb9811ce5b48c69652

# The JDK's postinst needs the man1 directory, which slim images strip.
RUN mkdir -p /usr/share/man/man1 \
    && apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates wget unzip libfontconfig1 python3-venv openjdk-17-jdk-headless \
        xvfb xauth libgl1 libgl1-mesa-dri libglx-mesa0 libegl1 libx11-6 libxcursor1 libxinerama1 libxext6 libxrandr2 libxrender1 libxi6 libxkbcommon0 \
    && rm -rf /var/lib/apt/lists/*

ENV XDG_DATA_HOME=/opt/godot/data \
    XDG_CONFIG_HOME=/opt/godot/config \
    XDG_CACHE_HOME=/opt/godot/cache \
    HOME=/tmp \
    ANDROID_HOME=/opt/android-sdk \
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64

WORKDIR /tmp/dl
RUN base="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}" \
    && wget -q "$base/SHA512-SUMS.txt" "$base/Godot_v${GODOT_VERSION}_linux.x86_64.zip" "$base/Godot_v${GODOT_VERSION}_export_templates.tpz" \
    && grep -E " Godot_v${GODOT_VERSION}_(linux.x86_64.zip|export_templates.tpz)$" SHA512-SUMS.txt | sha512sum -c - \
    && unzip -q "Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
    && mv "Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot \
    && mkdir -p "$XDG_DATA_HOME/godot/export_templates/${GODOT_TEMPLATES}" \
    && unzip -q -j "Godot_v${GODOT_VERSION}_export_templates.tpz" templates/version.txt templates/android_debug.apk templates/android_release.apk \
            templates/web_nothreads_debug.zip templates/web_nothreads_release.zip \
        -d "$XDG_DATA_HOME/godot/export_templates/${GODOT_TEMPLATES}" \
    && rm -rf /tmp/dl

RUN wget -q "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_CMDLINE_TOOLS}_latest.zip" -O /tmp/clt.zip \
    && echo "${ANDROID_CMDLINE_TOOLS_SHA1}  /tmp/clt.zip" | sha1sum -c - \
    && mkdir -p "$ANDROID_HOME/cmdline-tools" \
    && unzip -q /tmp/clt.zip -d "$ANDROID_HOME/cmdline-tools" \
    && mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" \
    && rm /tmp/clt.zip \
    && yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses > /dev/null \
    && "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" "platform-tools" "build-tools;36.1.0" "platforms;android-36" > /dev/null

COPY --from=tools requirements.txt /tmp/requirements.txt
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install --no-cache-dir -q -r /tmp/requirements.txt
ENV PATH=/opt/venv/bin:$PATH

RUN mkdir -p "$XDG_CONFIG_HOME/godot" "$XDG_CACHE_HOME" && chmod -R a+rwX /opt/godot && chmod -R a+rX "$ANDROID_HOME"

WORKDIR /work
