# McpDiffusion ---------------------------------------------------------------

#' @noRd
tools_mcpdiffusion <- function(config = NULL) {
  if (!requireNamespace("ellmer", quietly = TRUE)) {
    stop("The 'ellmer' package is required to enable McpDiffusion.",
         call. = FALSE)
  }

  if (!is.null(config)) {
    if (!requireNamespace("mcptools", quietly = TRUE)) {
      stop(paste(
        "The 'mcptools' package is required for custom MCP configuration.",
        "Use mcp_config = NULL for the default Insee server."
      ), call. = FALSE)
    }
    if (!is.character(config) || length(config) != 1L || is.na(config) ||
        !nzchar(config)) {
      stop("`mcp_config` must be NULL or a file path.", call. = FALSE)
    }
    outils <- mcptools::mcp_tools(config = config)
  } else {
    # mcptools 1.0.3 fails on JSON null schema fields. The small HTTP adapter
    # below avoids that bug without modifying the mcptools namespace.
    outils <- mcpdiffusion_tools_http(
      "https://mcpdiffusion.lab.sspcloud.fr/mcp"
    )
  }

  exclus <- c("send_feedback", "run_sparql", "RMES_run_sparql", "run_rmes_sparql")
  Filter(function(tool) !tool@name %in% exclus, outils)
}

# Streamable HTTP MCP client --------------------------------------------------

mcpdiffusion_client <- function(url = "https://mcpdiffusion.lab.sspcloud.fr/mcp") {
  if (!is.character(url) || length(url) != 1L || is.na(url) || !nzchar(url)) {
    stop("The MCP URL must be a single character string.", call. = FALSE)
  }
  if (!startsWith(tolower(url), "https://")) {
    stop("The remote MCP server must use HTTPS.", call. = FALSE)
  }

  env <- new.env(parent = emptyenv())
  env$url <- url
  env$session <- NULL
  env$next_id <- 0L
  env$tools <- NULL

  env$request <- function(method, params = NULL, notify = FALSE) {
    env$next_id <- env$next_id + 1L
    id <- env$next_id
    message <- list(jsonrpc = "2.0", method = method)
    if (!notify) message$id <- id
    if (!is.null(params)) message$params <- params

    req <- httr2::request(env$url)
    req <- httr2::req_method(req, "POST")
    req <- httr2::req_headers(req, Accept = "application/json, text/event-stream")
    req <- httr2::req_body_json(req, message, auto_unbox = TRUE)
    req <- httr2::req_timeout(req, 30)
    if (!is.null(env$session)) {
      req <- httr2::req_headers(req, `MCP-Session-Id` = env$session)
    }
    response <- httr2::req_perform(req)

    if (identical(method, "initialize")) {
      session <- httr2::resp_header(response, "mcp-session-id")
      if (!is.null(session) && nzchar(session)) env$session <- session
    }
    if (notify) return(invisible(NULL))

    text <- httr2::resp_body_string(response)
    content_type <- httr2::resp_content_type(response) %||% ""
    if (grepl("text/event-stream", content_type, fixed = TRUE)) {
      messages <- mcpdiffusion_parse_sse(text)
      indices <- vapply(messages, function(message) {
        identical(as.character(message$id), as.character(id))
      }, logical(1))
      if (!any(indices)) {
        stop("The MCP server did not answer the JSON-RPC request.", call. = FALSE)
      }
      text <- messages[[which(indices)[1]]]$json
    }

    payload <- jsonlite::fromJSON(text, simplifyVector = FALSE)
    if (!is.null(payload$error)) {
      stop("MCP error: ", payload$error$message, call. = FALSE)
    }
    if (is.null(payload$result)) {
      stop("The MCP server returned no result.", call. = FALSE)
    }
    payload$result
  }

  env$connect <- function() {
    if (!is.null(env$tools)) return(invisible(env$tools))
    env$request("initialize", list(
      protocolVersion = "2025-03-26",
      capabilities = stats::setNames(list(), character()),
      clientInfo = list(name = "doremifasol", version = "0.1")
    ))
    env$request("notifications/initialized", notify = TRUE)
    result <- env$request("tools/list")
    env$tools <- result$tools
    env$tools
  }

  env
}

mcpdiffusion_parse_sse <- function(text) {
  events <- strsplit(text, "\\r?\\n\\r?\\n", perl = TRUE)[[1]]
  messages <- list()
  for (event in events) {
    lignes <- strsplit(event, "\\r?\\n", perl = TRUE)[[1]]
    donnees <- grep("^data: ?", lignes, value = TRUE)
    if (!length(donnees)) next
    json <- paste(sub("^data: ?", "", donnees), collapse = "\n")
    payload <- tryCatch(
      jsonlite::fromJSON(json, simplifyVector = FALSE),
      error = function(e) NULL
    )
    if (is.null(payload) || is.null(payload$id)) next
    messages[[length(messages) + 1L]] <- list(
      id = payload$id,
      json = json
    )
  }
  messages
}

mcpdiffusion_tools_http <- function(url) {
  client <- mcpdiffusion_client(url)
  definitions <- client$connect()
  lapply(definitions, function(definition) {
    mcpdiffusion_tool(client, definition)
  })
}

mcpdiffusion_tool <- function(client, definition) {
  name <- definition$name
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name)) {
    stop("The MCP server returned a tool without a valid name.", call. = FALSE)
  }

  schema <- definition$inputSchema
  arguments <- mcpdiffusion_arguments(schema)
  fun <- function() {}
  formals(fun) <- stats::setNames(rep(list(quote(expr = )), length(arguments)), names(arguments))
  tableaux_arguments <- names(arguments)[vapply(arguments, function(argument) {
    inherits(argument, "ellmer::TypeArray")
  }, logical(1))]
  objets_arguments <- names(arguments)[vapply(arguments, function(argument) {
    inherits(argument, "ellmer::TypeObject")
  }, logical(1))]
  body(fun) <- substitute({
    call_info <- match.call()
    tool_args <- lapply(call_info[-1], eval)
    # jsonlite auto-unboxes length-one vectors; MCP arrays must remain arrays.
    for (nom in tableaux_arguments) {
      if (!is.null(tool_args[[nom]])) tool_args[[nom]] <- as.list(tool_args[[nom]])
    }
    # Empty JSON objects must be serialized as {}, not [].
    for (nom in objets_arguments) {
      if (is.list(tool_args[[nom]]) && !length(tool_args[[nom]])) {
        tool_args[[nom]] <- jsonlite::fromJSON("{}", simplifyVector = FALSE)
      }
    }
    result <- client$request("tools/call", list(
      name = tool_name,
      arguments = tool_args
    ))
    mcpdiffusion_result(result)
  }, list(
    client = client,
    tool_name = name,
    tableaux_arguments = tableaux_arguments,
    objets_arguments = objets_arguments
  ))

  ellmer::tool(
    fun,
    name = name,
    description = definition$description %||% "",
    arguments = arguments,
    annotations = list(
      read_only_hint = TRUE,
      destructive_hint = FALSE,
      idempotent_hint = TRUE
    )
  )
}

mcpdiffusion_arguments <- function(schema) {
  if (is.null(schema) || is.null(schema$properties)) return(list())
  required <- schema$required %||% character()
  args <- lapply(names(schema$properties), function(name) {
    mcpdiffusion_type(schema$properties[[name]], name %in% required)
  })
  stats::setNames(args, names(schema$properties))
}

mcpdiffusion_type <- function(definition, required = TRUE, description = NULL) {
  if (is.null(definition)) return(ellmer::type_string(required = required))
  description <- definition$description %||% description

  if (!is.null(definition$anyOf)) {
    types <- Filter(function(x) !identical(x$type, "null"), definition$anyOf)
    if (length(types) == 1L) {
      return(mcpdiffusion_type(
        types[[1]], required = required, description = description
      ))
    }
  }
  if (!is.null(definition$oneOf)) {
    types <- Filter(function(x) !identical(x$type, "null"), definition$oneOf)
    if (length(types) == 1L) {
      return(mcpdiffusion_type(
        types[[1]], required = required, description = description
      ))
    }
  }

  type <- definition$type
  if (is.list(type)) type <- type[[1]]
  if (length(type) > 1L) {
    types <- Filter(function(x) !identical(x, "null"), type)
    if (length(types) == 1L) type <- types[[1]]
  }
  if (length(type) == 0L || is.null(type) || length(type) != 1L) type <- "string"

  switch(
    type,
    string = ellmer::type_string(description, required = required),
    number = ellmer::type_number(description, required = required),
    integer = ellmer::type_integer(description, required = required),
    boolean = ellmer::type_boolean(description, required = required),
    array = ellmer::type_array(
      mcpdiffusion_type(definition$items %||% list(type = "string")),
      description,
      required = required
    ),
    object = {
      properties <- definition$properties
      if (is.null(properties) || !length(properties)) {
        type_object <- ellmer::type_object(
          .description = description,
          .required = required
        )
      } else {
        args <- lapply(names(properties), function(name) {
          mcpdiffusion_type(
            properties[[name]],
            name %in% (definition$required %||% character())
          )
        })
        args <- stats::setNames(args, names(properties))
        args$.description <- description
        args$.required <- required
        type_object <- do.call(ellmer::type_object, args)
      }
      # additionalProperties peut etre TRUE, FALSE ou un schema de valeur.
      additional <- definition$additionalProperties
      type_object@additional_properties <- isTRUE(additional) || is.list(additional)
      type_object
    },
    ellmer::type_string(description, required = required)
  )
}

mcpdiffusion_result <- function(result) {
  if (isTRUE(result$isError)) {
    texte <- vapply(result$content %||% list(), function(x) {
      if (identical(x$type, "text")) x$text else ""
    }, character(1))
    stop(paste(texte[nzchar(texte)], collapse = "\n"), call. = FALSE)
  }
  if (!is.null(result$structuredContent)) {
    return(jsonlite::toJSON(
      result$structuredContent,
      auto_unbox = TRUE,
      null = "null"
    ))
  }
  if (!is.null(result$content)) {
    texte <- vapply(result$content, function(x) {
      if (identical(x$type, "text")) {
        x$text
      } else {
        jsonlite::toJSON(x, auto_unbox = TRUE)
      }
    }, character(1))
    return(paste(texte, collapse = "\n"))
  }
  jsonlite::toJSON(result, auto_unbox = TRUE, null = "null")
}

`%||%` <- function(x, y) {
  if (is.null(x)) y else x
}
