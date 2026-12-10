# Compose stack: the fake WordPress origin (PHP built-in server).
backend backend1 {
    .host = "origin";
    .port = "8080";
}
