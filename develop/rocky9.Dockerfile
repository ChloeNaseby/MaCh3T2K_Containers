# =============================================================================
# Rocky Linux 9 development image with ROOT, for local testing and HPC use.
#
# Stages:
#   base  : OS packages (toolchain, debuggers, ROOT dependencies, Python)
#   root  : downloads ROOT and unpacks it to /opt/root
#   venv  : Python venv with the scientific stack in /opt/venv
#   dev   : base + /opt/root + /opt/venv, for testing code bind-mounted at /work
#   build : compiles custom packages and installs them under /opt/<name>
#   final : dev + the /opt/<name> install trees from build (default target)
#
# Build:
#   docker build -f rocky9.Dockerfile -t rocky9-root .
#   docker build -f rocky9.Dockerfile --target dev -t rocky9-root:dev .
#
# Test code that persists on the host:
#   docker run --rm -it -v /path/to/code:/work rocky9-root:dev
#
# Convert to Apptainer with rocky9.def (it re-applies ENV that host variables
# would otherwise override):
#   apptainer build --sandbox rocky9_root/ rocky9.def
#   apptainer shell --cleanenv --bind /path/to/code:/work rocky9_root/
# =============================================================================

ARG ROOT_VERSION=6.42.02
# Must be an EL9 build.
ARG ROOT_PLATFORM=Linux-almalinux9.9-x86_64-gcc11.5
# PyROOT only works with the Python it was built against (not the system
# python3.9): check with `root-config --python-version`.
ARG PYTHON_VERSION=3.12

# ---- base -------------------------------------------------------------------
FROM docker.io/rockylinux/rockylinux:9 AS base
ARG PYTHON_VERSION

# CRB and EPEL provide several ROOT dependencies (xrootd, pythia8, unuran...).
RUN dev_tools="gcc gcc-c++ gcc-gfortran binutils make cmake ninja-build \
        autoconf automake libtool pkgconf-pkg-config ccache \
        gdb valgrind strace vim-enhanced git openssh-clients patch diffutils \
        which file less findutils procps-ng tar gzip bzip2 xz zstd unzip \
        wget rsync" \
 && root_deps="libX11-devel libXpm-devel libXft-devel libXext-devel \
        mesa-libGL-devel mesa-libGLU-devel glew-devel ftgl-devel gl2ps-devel \
        freetype-devel libpng-devel libjpeg-turbo-devel giflib-devel \
        libtiff-devel openssl-devel pcre2-devel zlib-devel xz-devel lz4-devel \
        libzstd-devel xxhash-devel libxml2-devel sqlite-devel fftw-devel \
        gsl-devel cfitsio-devel tbb-devel davix-devel xrootd-client-devel \
        libuuid-devel readline-devel graphviz-devel nlohmann-json-devel \
        pythia8-devel unuran-devel" \
 && python="python${PYTHON_VERSION} python${PYTHON_VERSION}-devel \
        python${PYTHON_VERSION}-pip" \
 && dnf -y install dnf-plugins-core epel-release \
 && dnf config-manager --set-enabled crb \
 && dnf -y upgrade \
 && dnf -y install --setopt=install_weak_deps=False \
        ${dev_tools} ${root_deps} ${python} \
 && dnf clean all \
 && rm -rf /var/cache/dnf

# ---- root -------------------------------------------------------------------
# Only /opt/root leaves this stage, so the tarball never reaches the image.
FROM base AS root
ARG ROOT_VERSION
ARG ROOT_PLATFORM

RUN curl -fsSL --retry 5 --retry-delay 10 -o /tmp/root.tar.gz \
        "https://root.cern/download/root_v${ROOT_VERSION}.${ROOT_PLATFORM}.tar.gz" \
 && tar -xzf /tmp/root.tar.gz -C /opt

# ---- venv -------------------------------------------------------------------
FROM base AS venv
ARG PYTHON_VERSION

RUN "python${PYTHON_VERSION}" -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir --upgrade pip setuptools wheel \
 && /opt/venv/bin/pip install --no-cache-dir \
        numpy scipy matplotlib pandas uproot iminuit pyyaml ipython

# ---- dev --------------------------------------------------------------------
FROM base AS dev

COPY --from=root /opt/root /opt/root
COPY --from=venv /opt/venv /opt/venv

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    VIRTUAL_ENV=/opt/venv \
    ROOTSYS=/opt/root \
    PATH=/opt/venv/bin:/opt/root/bin:${PATH} \
    LD_LIBRARY_PATH=/opt/root/lib \
    PYTHONPATH=/opt/root/lib \
    CMAKE_PREFIX_PATH=/opt/root
# Keep the ENV above in sync with %environment in rocky9.def.

# Mount points for host directories: code under /work, large inputs/outputs
# under /data.
RUN mkdir -p /work /data
WORKDIR /opt
CMD ["/bin/bash"]

# ---- build ------------------------------------------------------------------
# Build custom packages here and install them under /opt/<name>; only the
# install trees are copied into final, not sources or build directories. e.g.
#
#   RUN git clone --depth 1 --branch <tag> <repo-url> /tmp/src/<name> \
#    && cmake -S /tmp/src/<name> -B /tmp/build/<name> -G Ninja \
#           -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/<name> \
#    && cmake --build /tmp/build/<name> -j"$(nproc)" \
#    && cmake --install /tmp/build/<name>
#

FROM dev AS build
#build mach3

RUN mkdir -p /etc/ssh && ssh-keyscan github.com >> /etc/ssh/ssh_known_hosts
RUN --mount=type=ssh git clone --depth 1 --branch v2.7.1 git@github.com:mach3-software/MaCh3.git /opt/MaCh3_core \
&& cd /opt/MaCh3_core/ \
&& mkdir build \
&& cd build 

RUN --mount=type=ssh cd /opt/MaCh3_core/build \
&& cmake ../ -DCUDAProb3Linear_ENABLED=TRUE -DNuFASTLinear_ENABLED=TRUE \
&& make -j"$(nproc)" \
&& make install 

RUN --mount=type=ssh cd /opt \
&& git clone --depth=1 --branch=develop git@github.com:t2k-software/MaCh3.git /opt/MaCh3_t2k

#will need gitlab keys too
RUN ssh-keyscan git.t2k.org >> /etc/ssh/ssh_known_hosts
RUN --mount=type=ssh source /opt/MaCh3_core/build/bin/setup.MaCh3.sh \
&& cd /opt/MaCh3_t2k \
&& bash setup_inputs.sh 

RUN --mount=type=ssh source /opt/MaCh3_core/build/bin/setup.MaCh3.sh \
&& cd /opt/MaCh3_t2k \
&& mkdir build && cd build \
&& cmake ../ -DUse_External_MaCh3=ON \
&& make -j"$(nproc)" \
&& make install


# For private repos, clone over ssh with `RUN --mount=type=ssh ...` and build
# with `docker build --ssh default ...`. Packages installed with dnf here don't
# reach final: put runtime dependencies in base instead.

# ---- final ------------------------------------------------------------------
FROM dev AS final

COPY --from=build /opt/MaCh3_core /opt/MaCh3_core
COPY --from=build /opt/MaCh3_t2k /opt/MaCh3_t2k
#source the setup script for MaCh3_core on load
#source the setup script for MaCh3_t2k on load
ENV ROOT_SETUP=/opt/root/bin/thisroot.sh
ENV MaCh3_core_SETUP=/opt/MaCh3_core/build/bin/setup.MaCh3.sh
ENV MaCh3_t2k_SETUP=/opt/MaCh3_t2k/build/bin/setup.MaCh3T2K.sh
RUN chmod +x $MaCh3_core_SETUP $MaCh3_t2k_SETUP
RUN cd /opt/ \
&& echo "#!/bin/bash" > /opt/setup_MaCh3.sh \
&& echo "source $ROOT_SETUP" >> /opt/setup_MaCh3.sh \
&& echo "source $MaCh3_core_SETUP" >> /opt/setup_MaCh3.sh \
&& echo "source $MaCh3_t2k_SETUP" >> /opt/setup_MaCh3.sh \
&& chmod +x /opt/setup_MaCh3.sh
ENV SETUP_MaCh3=/opt/setup_MaCh3.sh
