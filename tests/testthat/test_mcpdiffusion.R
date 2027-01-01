test_that("le client MCP valide son URL", {
  expect_error(mcpdiffusion_client(""), "single character string")
  expect_error(mcpdiffusion_client(NA_character_), "single character string")
  expect_error(mcpdiffusion_client("http://example.org/mcp"), "must use HTTPS")
  client <- mcpdiffusion_client("https://example.org/mcp")
  expect_true(is.function(client$request))
  expect_true(is.function(client$connect))
})

test_that("le parsing SSE conserve les messages JSON et ignore le bruit", {
  texte <- paste(
    "event: message",
    "data: {\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"ok\":true}}",
    "",
    "data: not json",
    "data: {\"jsonrpc\":\"2.0\",\"result\":{\"id\":null}}",
    "",
    "data: {\"jsonrpc\":\"2.0\",\"id\":2,",
    "data: \"result\":{\"ok\":false}}",
    sep = "\n"
  )
  messages <- mcpdiffusion_parse_sse(texte)
  expect_length(messages, 2L)
  expect_equal(messages[[1]]$id, 1)
  expect_match(messages[[1]]$json, '"ok":true', fixed = TRUE)
  expect_equal(messages[[2]]$id, 2)
  expect_match(messages[[2]]$json, '"ok":false', fixed = TRUE)
  expect_length(mcpdiffusion_parse_sse("no data here"), 0L)
})

test_that("le client MCP envoie les requêtes JSON-RPC et suit la session", {
  session <- "session-test"
  requests <- list()
  httr2::local_mocked_responses(function(req) {
    requests[[length(requests) + 1L]] <<- req
    responses <- list(
      httr2::response(
        status_code = 200,
        headers = list(`content-type` = "application/json", `mcp-session-id` = session),
        body = charToRaw('{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-03-26"}}')
      ),
      httr2::response(
        status_code = 202,
        headers = list(`content-type` = "application/json"),
        body = raw()
      ),
      httr2::response(
        status_code = 200,
        headers = list(`content-type` = "application/json"),
        body = charToRaw('{"jsonrpc":"2.0","id":3,"result":{"tools":[]}}')
      )
    )
    responses[[length(requests)]]
  })
  client <- mcpdiffusion_client("https://example.org/mcp")
  expect_equal(client$connect(), list())
  expect_length(requests, 3L)
  expect_equal(requests[[1]]$body$data$method, "initialize")
  expect_equal(requests[[2]]$body$data$method, "notifications/initialized")
  expect_null(requests[[2]]$body$data$id)
  expect_equal(requests[[3]]$body$data$method, "tools/list")
  expect_equal(requests[[3]]$headers$`MCP-Session-Id`, session)
  expect_equal(client$connect(), list())
  expect_length(requests, 3L)
})

test_that("le client MCP lit les réponses SSE et remonte les erreurs", {
  payload <- '{"jsonrpc":"2.0","id":1,"result":{"ok":true}}'
  sse <- paste0("event: message\ndata: ", payload, "\n\n")
  httr2::local_mocked_responses(list(
    httr2::response(
      status_code = 200,
      headers = list(`content-type` = "text/event-stream"),
      body = charToRaw(sse)
    )
  ))
  client <- mcpdiffusion_client("https://example.org/mcp")
  expect_equal(client$request("tools/list"), list(ok = TRUE))

  httr2::local_mocked_responses(list(
    httr2::response(
      status_code = 200,
      headers = list(`content-type` = "application/json"),
      body = charToRaw('{"jsonrpc":"2.0","id":2,"error":{"message":"boom"}}')
    )
  ))
  expect_error(client$request("tools/list"), "MCP error: boom")

  httr2::local_mocked_responses(list(
    httr2::response(
      status_code = 200,
      headers = list(`content-type` = "application/json"),
      body = charToRaw('{"jsonrpc":"2.0","id":3}')
    )
  ))
  expect_error(client$request("tools/list"), "no result")
})

test_that("le client MCP signale une réponse SSE sans identifiant attendu", {
  httr2::local_mocked_responses(list(
    httr2::response(
      status_code = 200,
      headers = list(`content-type` = "text/event-stream"),
      body = charToRaw('data: {"jsonrpc":"2.0","id":99,"result":{}}\n\n')
    )
  ))
  client <- mcpdiffusion_client("https://example.org/mcp")
  expect_error(client$request("tools/list"), "did not answer")
})

test_that("les types MCP couvrent les schemas courants et nullable", {
  skip_if_not_installed("ellmer")
  expect_s3_class(mcpdiffusion_type(NULL), "ellmer::TypeBasic")
  expect_equal(mcpdiffusion_type(NULL)@type, "string")
  expect_equal(mcpdiffusion_type(list(type = "number"))@type, "number")
  expect_equal(mcpdiffusion_type(list(type = "integer"))@type, "integer")
  expect_equal(mcpdiffusion_type(list(type = "boolean"))@type, "boolean")
  expect_s3_class(
    mcpdiffusion_type(list(type = "array", items = list(type = "integer"))),
    "ellmer::TypeArray"
  )
  expect_equal(mcpdiffusion_type(list(type = c("string", "null")))@type, "string")
  expect_equal(
    mcpdiffusion_type(list(oneOf = list(list(type = "string"), list(type = "null"))))@type,
    "string"
  )
  expect_equal(mcpdiffusion_type(list(type = character()))@type, "string")
  expect_equal(mcpdiffusion_type(list(type = "unknown"))@type, "string")
  expect_true(mcpdiffusion_type(
    list(type = "object", additionalProperties = TRUE)
  )@additional_properties)
  expect_s3_class(
    mcpdiffusion_type(list(
      type = "object",
      properties = list(x = list(type = "string")),
      required = "x"
    )),
    "ellmer::TypeObject"
  )
})

test_that("les résultats MCP non textuels et sans contenu sont sérialisés", {
  expect_match(
    mcpdiffusion_result(list(content = list(list(type = "image", data = "abc")))),
    "image",
    fixed = TRUE
  )
  expect_match(mcpdiffusion_result(list(foo = "bar")), "foo", fixed = TRUE)
  expect_error(
    mcpdiffusion_result(list(isError = TRUE, content = list(
      list(type = "text", text = "erreur"), list(type = "image")
    ))),
    "erreur"
  )
})

test_that("les outils HTTP MCP excluent les outils dangereux", {
  skip_if_not_installed("ellmer")
  fake_tools <- list(
    ellmer::tool(function() NULL, description = "test", name = "search_melodi_datasets"),
    ellmer::tool(function() NULL, description = "test", name = "send_feedback"),
    ellmer::tool(function() NULL, description = "test", name = "run_sparql")
  )
  testthat::local_mocked_bindings(
    mcpdiffusion_tools_http = function(url) fake_tools,
    .package = "doremifasol"
  )
  outils <- tools_mcpdiffusion()
  expect_equal(vapply(outils, function(x) x@name, character(1)), "search_melodi_datasets")
})
