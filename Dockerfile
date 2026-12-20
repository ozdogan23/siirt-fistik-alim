# Yayın paketi: Lean çekirdeği derlenir, Python sunucusuyla birlikte çalışır.
# 1. aşama: Lean'i kur, derle, bütün kanıtları ve testleri kontrol et.
FROM debian:bookworm-slim AS derle
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates git \
    && rm -rf /var/lib/apt/lists/*
RUN curl -sSfL https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh \
    | sh -s -- -y --default-toolchain none
ENV PATH="/root/.elan/bin:${PATH}"
WORKDIR /uyg
COPY lean/lean-toolchain lean/lakefile.lean lean/
RUN cd lean && elan toolchain install $(cat lean-toolchain)
COPY lean lean
COPY web web
COPY ornek ornek
RUN cd lean && lake build && lake exe fistik test \
    && lake exe fistik site ../web/uygulama ../site

# 2. aşama: yalnızca çalışması gerekenler.
FROM python:3.12-slim-bookworm
WORKDIR /uyg
COPY --from=derle /uyg/lean/.lake/build/bin/fistik lean/.lake/build/bin/fistik
COPY --from=derle /uyg/site site
COPY web/sunucu.py web/sunucu.py
COPY ornek ornek
ENV HOST=0.0.0.0 PORT=10000 FISTIK_HTTPS=1 FISTIK_ORNEK=1 PYTHONUNBUFFERED=1
# Sunum modu: giriş ekranında demo şifreleri görünür. Sunumdan sonra bu satırı silin.
ENV FISTIK_DEMO_GIRIS=1
EXPOSE 10000
CMD ["python", "web/sunucu.py"]
