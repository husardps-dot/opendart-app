-- funkcje pomocnicze używane w wyzwalaczach muszą działać też dla funkcji serwera (service_role)
grant usage on schema private to service_role;
grant execute on all functions in schema private to service_role;
