from urllib.parse import urlsplit


def is_local(url):
    return urlsplit(url).hostname in ("localhost", "127.0.0.1")
