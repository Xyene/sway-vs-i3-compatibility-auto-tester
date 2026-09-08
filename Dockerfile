FROM sway-dev:trixie
USER root
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    wf-recorder ffmpeg \
    libanyevent-i3-perl libx11-xcb-perl libanyevent-perl libev-perl \
    libextutils-pkgconfig-perl libinline-c-perl libjson-xs-perl \
    libtest-differences-perl libfile-slurp-perl libtry-tiny-perl \
    libx11-protocol-perl libipc-run-perl libxcb-xkb-dev \
    fonts-dejavu-core x11-xserver-utils x11-utils xauth procps psmisc \
    i3-wm xvfb grim python3-pil \
    && rm -rf /var/lib/apt/lists/*
USER builder
WORKDIR /rig
CMD ["sleep", "infinity"]
