(:
  restxq-semreg.xqm
  BaseX RESTXQ content negotiation module for AgGateway semreg
  DataBOM Stewardship Metadata vocabulary

  Implements W3C Cool URIs 303 redirect pattern per:
  https://www.w3.org/TR/cooluris/#r303uri

  Adapted from Baskauf/guid-o-matic (GPL-3.0)
  https://github.com/baskaufs/guid-o-matic

  Deploy to: [BaseX installation]/webapp/restxq-semreg.xqm
  Load vocabulary: run load-semreg-db.xq in BaseX GUI

  Serves:
    GET /semreg/{id}          303 redirect based on Accept header
    GET /semreg/{id}.ttl      text/turtle
    GET /semreg/{id}.json     application/ld+json
    GET /semreg/{id}.rdf      application/rdf+xml
    GET /semreg/{id}.htm      text/html
    GET /semreg/dump.ttl      full vocabulary dump as Turtle
    GET /semreg/search?q=…    full-text concept search (HTML)
    GET /semreg/search.json?q=… full-text concept search (JSON-LD)
:)

module namespace page = 'http://pinnaclesystemsgroup.com/semreg';

declare namespace rdf =
  'http://www.w3.org/1999/02/22-rdf-syntax-ns#';
declare namespace skos =
  'http://www.w3.org/2004/02/skos/core#';
declare namespace dcterms =
  'http://purl.org/dc/terms/';
declare namespace xsd =
  'http://www.w3.org/2001/XMLSchema#';

(:
  ── CONFIGURATION ──────────────────────────────────────
  Change these to match your deployment
:)
declare variable $page:base-iri :=
  'https://w3id.org/aggateway/semreg/databom-stewardship_';
declare variable $page:scheme-iri :=
  'https://w3id.org/aggateway/semreg/databom-stewardship/';
declare variable $page:db-name :=
  'semreg-databom';
declare variable $page:vocab-label :=
  'DataBOM Stewardship Metadata';

(: Max-age for static vocabulary resources (24 h) :)
declare variable $page:cache-max-age := 'max-age=86400';

(:
  ══════════════════════════════════════════════════════════
  HELPERS: STRING ESCAPING
  Prevent malformed Turtle / JSON-LD when literal values
  contain backslashes, double-quotes, or line endings.
  ══════════════════════════════════════════════════════════
:)

(:
  Escape a string for embedding inside a Turtle quoted literal.
  Turtle requires \\ \\" \\n \\r \\t.
:)
declare function page:escape-turtle(
    $s as xs:string) as xs:string {
  let $s := replace($s, '\\',   '\\\\')
  let $s := replace($s, '"',    '\\"')
  let $s := replace($s, '&#10;','\\n')
  let $s := replace($s, '&#13;','\\r')
  let $s := replace($s, '&#9;', '\\t')
  return $s
};

(:
  Escape a string for embedding inside a JSON string value.
  JSON requires \\ \" \n \r \t and escaping U+0000–U+001F.
:)
declare function page:escape-json(
    $s as xs:string) as xs:string {
  let $s := replace($s, '\\',    '\\\\')
  let $s := replace($s, '"',     '\\"')
  let $s := replace($s, '&#10;', '\\n')
  let $s := replace($s, '&#13;', '\\r')
  let $s := replace($s, '&#9;',  '\\t')
  return $s
};

(:
  ══════════════════════════════════════════════════════════
  HELPERS: CONTENT NEGOTIATION
  ══════════════════════════════════════════════════════════
:)

declare function page:determine-extension(
    $accept as xs:string) as xs:string {
  if (contains($accept, 'text/turtle'))
  then 'ttl'
  else if (contains($accept, 'application/ld+json')
        or contains($accept, 'application/json'))
  then 'json'
  else if (contains($accept, 'application/rdf+xml')
        or contains($accept, 'application/xml'))
  then 'rdf'
  else 'htm'
};

declare function page:determine-media-type(
    $ext as xs:string) as xs:string {
  if ($ext = 'ttl')  then 'text/turtle'
  else if ($ext = 'json') then 'application/ld+json'
  else if ($ext = 'rdf')  then 'application/rdf+xml'
  else 'text/html'
};

(:
  ══════════════════════════════════════════════════════════
  HELPERS: DATABASE ACCESS
  ══════════════════════════════════════════════════════════
:)

(:
  Fetch the graph once to avoid repeated db:get calls.
:)
declare function page:graph() {
  db:get($page:db-name)
};

declare function page:concept-exists(
    $local-id as xs:string) as xs:boolean {
  let $iri := $page:base-iri || $local-id
  return exists(
    page:graph()/rdf:RDF/rdf:Description[@rdf:about = $iri]
  )
};

(:
  Look up the English prefLabel for an IRI, falling back to the
  IRI itself when no label is stored (e.g. external broader concepts).
:)
declare function page:label-for-iri(
    $iri as xs:string) as xs:string {
  let $label := page:graph()/rdf:RDF/rdf:Description[
    @rdf:about = $iri]/skos:prefLabel[@xml:lang='en']
  return
    if ($label) then string($label[1])
    else $iri
};

(:
  ── HELPER: GENERATE 404 RESPONSE ───────────────────────
:)
declare function page:not-found($id as xs:string) {
  <rest:response>
    <http:response status="404">
      <http:header name="Content-Type"
        value="text/plain; charset=UTF-8"/>
    </http:response>
  </rest:response>,
  '404 Not Found: "' || $id || '" is not in the semreg database.'
};

(:
  ── HELPER: SHARED RESPONSE HEADERS ─────────────────────
  Returns a rest:response element with common headers:
  Content-Type, Cache-Control, and CORS.
:)
declare function page:ok-response(
    $content-type as xs:string) as element() {
  <rest:response>
    <http:response status="200">
      <http:header name="Content-Type"
        value="{$content-type}"/>
      <http:header name="Cache-Control"
        value="{$page:cache-max-age}"/>
      <http:header name="Access-Control-Allow-Origin"
        value="*"/>
      <http:header name="Access-Control-Allow-Methods"
        value="GET, HEAD, OPTIONS"/>
    </http:response>
  </rest:response>
};

(:
  ══════════════════════════════════════════════════════════
  SERIALIZERS
  ══════════════════════════════════════════════════════════
:)

(:
  ── SERIALIZE AS TURTLE ─────────────────────────────────
:)
declare function page:serialize-turtle(
    $local-id as xs:string) as xs:string {
  let $iri     := $page:base-iri || $local-id
  let $concept := page:graph()/rdf:RDF/rdf:Description[
    @rdf:about = $iri]
  let $pref-label  := $concept/skos:prefLabel[@xml:lang='en']
  let $alt-labels  := $concept/skos:altLabel[@xml:lang='en']
  let $definition  := $concept/skos:definition[@xml:lang='en']
  let $broader     := $concept/skos:broader/@rdf:resource
  let $narrower    := $concept/skos:narrower/@rdf:resource
  let $in-scheme   := $concept/skos:inScheme/@rdf:resource
  (: Collect property lines; trailing ';' on every line is
     valid Turtle 1.1 even when followed by '.'. :)
  let $props := (
    '    a skos:Concept',
    if ($pref-label)
      then '    skos:prefLabel "' ||
        page:escape-turtle($pref-label[1]/text()) || '"@en'
      else (),
    for $al in $alt-labels
      return '    skos:altLabel "' ||
        page:escape-turtle($al/text()) || '"@en',
    if ($definition)
      then '    skos:definition "' ||
        page:escape-turtle($definition[1]/text()) || '"@en'
      else (),
    for $b in $broader
      return '    skos:broader <' || string($b) || '>',
    for $n in $narrower
      return '    skos:narrower <' || string($n) || '>',
    if ($in-scheme)
      then '    skos:inScheme <' ||
        string($in-scheme) || '>'
      else ()
  )
  (: Join properties with ' ;\n', close with ' .\n' :)
  return string-join((
    '@prefix skos: <http://www.w3.org/2004/02/skos/core#> .',
    '@prefix dcterms: <http://purl.org/dc/terms/> .',
    '@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .',
    '',
    '<' || $iri || '>',
    string-join($props, ' ;&#10;') || ' .',
    ''
  ), '&#10;')
};

(:
  ── SERIALIZE AS JSON-LD ────────────────────────────────
:)
declare function page:serialize-jsonld(
    $local-id as xs:string) as xs:string {
  let $iri     := $page:base-iri || $local-id
  let $concept := page:graph()/rdf:RDF/rdf:Description[
    @rdf:about = $iri]
  let $pref-label  := $concept/skos:prefLabel[@xml:lang='en']
  let $alt-labels  := $concept/skos:altLabel[@xml:lang='en']
  let $definition  := $concept/skos:definition[@xml:lang='en']
  let $broader     := $concept/skos:broader/@rdf:resource
  let $narrower    := $concept/skos:narrower/@rdf:resource
  (: Build a sequence of "key": value lines (no trailing comma
     on the last one); then join and wrap in {}. :)
  let $fields := (
    '"@id": "' || page:escape-json($iri) || '"',
    '"@type": "skos:Concept"',
    if ($pref-label)
      then '"prefLabel": {"@value": "' ||
        page:escape-json($pref-label[1]/text()) ||
        '", "@language": "en"}'
      else (),
    if (exists($alt-labels))
      then '"altLabel": [' || string-join(
        $alt-labels ! ('{"@value": "' ||
          page:escape-json(./text()) ||
          '", "@language": "en"}'),
        ', ') || ']'
      else (),
    if ($definition)
      then '"definition": {"@value": "' ||
        page:escape-json($definition[1]/text()) ||
        '", "@language": "en"}'
      else (),
    if ($broader)
      then '"broader": "' ||
        page:escape-json(string($broader[1])) || '"'
      else (),
    if (exists($narrower))
      then '"narrower": [' || string-join(
        $narrower ! ('"' || page:escape-json(string(.)) || '"'),
        ', ') || ']'
      else (),
    '"inScheme": "' || page:escape-json($page:scheme-iri) || '"'
  )
  return string-join((
    '{',
    '  "@context": {',
    '    "skos": "http://www.w3.org/2004/02/skos/core#",',
    '    "prefLabel":  {"@id": "skos:prefLabel"},',
    '    "altLabel":   {"@id": "skos:altLabel"},',
    '    "definition": {"@id": "skos:definition"},',
    '    "broader":    {"@id": "skos:broader",  "@type": "@id"},',
    '    "narrower":   {"@id": "skos:narrower", "@type": "@id"},',
    '    "inScheme":   {"@id": "skos:inScheme", "@type": "@id"}',
    '  },',
    string-join($fields ! ('  ' || .), ',&#10;'),
    '}'
  ), '&#10;')
};

(:
  ── SERIALIZE AS RDF/XML ────────────────────────────────
:)
declare function page:serialize-rdfxml(
    $local-id as xs:string) as element() {
  let $iri     := $page:base-iri || $local-id
  let $concept := page:graph()/rdf:RDF/rdf:Description[
    @rdf:about = $iri]
  let $pref-label  := $concept/skos:prefLabel[@xml:lang='en']
  let $alt-labels  := $concept/skos:altLabel[@xml:lang='en']
  let $definition  := $concept/skos:definition[@xml:lang='en']
  let $broader     := $concept/skos:broader/@rdf:resource
  let $narrower    := $concept/skos:narrower/@rdf:resource
  let $in-scheme   := $concept/skos:inScheme/@rdf:resource
  return
  <rdf:RDF
      xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
      xmlns:skos="http://www.w3.org/2004/02/skos/core#"
      xmlns:dcterms="http://purl.org/dc/terms/">
    <skos:Concept rdf:about="{$iri}">
      {if ($pref-label)
       then <skos:prefLabel xml:lang="en">
              {$pref-label[1]/text()}
            </skos:prefLabel>
       else ()}
      {for $al in $alt-labels
       return <skos:altLabel xml:lang="en">
                {$al/text()}
              </skos:altLabel>}
      {if ($definition)
       then <skos:definition xml:lang="en">
              {$definition[1]/text()}
            </skos:definition>
       else ()}
      {for $b in $broader
       return <skos:broader rdf:resource="{string($b)}"/>}
      {for $n in $narrower
       return <skos:narrower rdf:resource="{string($n)}"/>}
      {if ($in-scheme)
       then <skos:inScheme
              rdf:resource="{string($in-scheme)}"/>
       else ()}
    </skos:Concept>
  </rdf:RDF>
};

(:
  ── GENERATE HTML CONCEPT PAGE ──────────────────────────
:)
declare function page:generate-html(
    $local-id as xs:string) as element() {
  let $iri     := $page:base-iri || $local-id
  let $concept := page:graph()/rdf:RDF/rdf:Description[
    @rdf:about = $iri]
  let $label   := (
    $concept/skos:prefLabel[@xml:lang='en'],
    $local-id)[1]
  let $alt-labels := $concept/skos:altLabel[@xml:lang='en']
  let $defn    := $concept/skos:definition[@xml:lang='en']
  let $broader := $concept/skos:broader/@rdf:resource
  let $narrower:= $concept/skos:narrower/@rdf:resource
  return
  <html xmlns="http://www.w3.org/1999/xhtml" lang="en">
    <head>
      <meta charset="UTF-8"/>
      <meta name="viewport"
        content="width=device-width, initial-scale=1"/>
      <title>{string($label)} — {$page:vocab-label}</title>
      <style>
        body {{ font-family: Arial, sans-serif;
               max-width: 820px; margin: 2em auto;
               padding: 0 1em; color: #1a1a1a; }}
        h1 {{ color: #1A5C5C; border-bottom:
             2px solid #1A5C5C; padding-bottom: 0.3em; }}
        .iri {{ font-family: monospace; font-size: 0.85em;
               color: #444; background: #f5f5f5;
               padding: 0.2em 0.4em; border-radius: 3px;
               word-break: break-all; }}
        .section {{ margin: 1.2em 0; }}
        .label {{ font-weight: bold; color: #1A5C5C; }}
        a {{ color: #1A5C5C; }}
        ul {{ margin: 0.3em 0 0 1.2em; }}
        .alt-labels {{ font-style: italic; color: #555; }}
        .formats {{ margin-top: 2em; padding: 0.8em 1em;
                   background: #E8F4F4; border-radius: 4px; }}
        .formats a {{ margin-right: 1em; }}
        .back {{ margin-top: 1.5em; font-size: 0.9em; }}
      </style>
    </head>
    <body>
      <h1>{string($label)}</h1>

      <div class="section">
        <span class="label">IRI: </span>
        <span class="iri">{$iri}</span>
      </div>

      {if (exists($alt-labels))
       then <div class="section">
              <span class="label">Also known as: </span>
              <span class="alt-labels">
                {string-join($alt-labels/text(), '; ')}
              </span>
            </div>
       else ()}

      {if ($defn)
       then <div class="section">
              <span class="label">Definition: </span>
              {string($defn)}
            </div>
       else ()}

      {if (exists($broader))
       then <div class="section">
              <span class="label">Broader concept: </span>
              <ul>
                {for $b in $broader
                 let $b-iri := string($b)
                 let $b-local := substring-after(
                   $b-iri, $page:base-iri)
                 let $b-label := page:label-for-iri($b-iri)
                 return <li>
                   {if ($b-local != '')
                    then <a href="{$b-local}.htm">{$b-label}</a>
                    else <a href="{$b-iri}">{$b-label}</a>}
                 </li>}
              </ul>
            </div>
       else ()}

      {if (exists($narrower))
       then <div class="section">
              <span class="label">Narrower concepts: </span>
              <ul>
                {for $n in $narrower
                 let $n-iri := string($n)
                 let $n-local := substring-after(
                   $n-iri, $page:base-iri)
                 let $n-label := page:label-for-iri($n-iri)
                 return <li>
                   {if ($n-local != '')
                    then <a href="{$n-local}.htm">{$n-label}</a>
                    else <a href="{$n-iri}">{$n-label}</a>}
                 </li>}
              </ul>
            </div>
       else ()}

      <div class="formats">
        <span class="label">Other formats: </span>
        <a href="{$local-id}.ttl">Turtle</a>
        <a href="{$local-id}.json">JSON-LD</a>
        <a href="{$local-id}.rdf">RDF/XML</a>
      </div>

      <div class="back">
        <a href="/semreg/">← Back to vocabulary index</a>
      </div>
    </body>
  </html>
};

(:
  ══════════════════════════════════════════════════════════
  RESTXQ HANDLER FUNCTIONS
  ══════════════════════════════════════════════════════════
:)

(:
  ── MAIN HANDLER: extensionless URI → 303 redirect ───────
  Linked Data entry point — redirect based on Accept header.
:)
declare
  %rest:path('/semreg/{$local-id}')
  %rest:GET
  %rest:header-param('Accept', '{$accept}', 'text/html')
function page:content-negotiation(
    $local-id as xs:string,
    $accept as xs:string)
{
  if (page:concept-exists($local-id))
  then
    let $ext := page:determine-extension($accept)
    return
    <rest:response>
      <http:response status="303">
        <http:header name="location"
          value="{$local-id}.{$ext}"/>
        <http:header name="Vary"
          value="Accept"/>
        <http:header name="Access-Control-Allow-Origin"
          value="*"/>
      </http:response>
    </rest:response>
  else
    page:not-found($local-id)
};

(:
  ── TURTLE HANDLER: /semreg/{id}.ttl ────────────────────
:)
declare
  %rest:path('/semreg/{$local-id}.ttl')
  %rest:GET
  %output:media-type('text/turtle')
  %output:encoding('UTF-8')
function page:get-turtle($local-id as xs:string)
{
  if (page:concept-exists($local-id))
  then (
    page:ok-response('text/turtle; charset=UTF-8'),
    page:serialize-turtle($local-id)
  )
  else page:not-found($local-id)
};

(:
  ── JSON-LD HANDLER: /semreg/{id}.json ──────────────────
:)
declare
  %rest:path('/semreg/{$local-id}.json')
  %rest:GET
  %output:media-type('application/ld+json')
  %output:encoding('UTF-8')
function page:get-jsonld($local-id as xs:string)
{
  if (page:concept-exists($local-id))
  then (
    page:ok-response('application/ld+json; charset=UTF-8'),
    page:serialize-jsonld($local-id)
  )
  else page:not-found($local-id)
};

(:
  ── RDF/XML HANDLER: /semreg/{id}.rdf ───────────────────
  Previously missing; required because content-negotiation
  can redirect here when Accept: application/rdf+xml.
:)
declare
  %rest:path('/semreg/{$local-id}.rdf')
  %rest:GET
  %output:media-type('application/rdf+xml')
  %output:encoding('UTF-8')
function page:get-rdfxml($local-id as xs:string)
{
  if (page:concept-exists($local-id))
  then (
    page:ok-response('application/rdf+xml; charset=UTF-8'),
    page:serialize-rdfxml($local-id)
  )
  else page:not-found($local-id)
};

(:
  ── HTML HANDLER: /semreg/{id}.htm ──────────────────────
:)
declare
  %rest:path('/semreg/{$local-id}.htm')
  %rest:GET
  %output:media-type('text/html')
  %output:encoding('UTF-8')
function page:get-html($local-id as xs:string)
{
  if (page:concept-exists($local-id))
  then (
    page:ok-response('text/html; charset=UTF-8'),
    page:generate-html($local-id)
  )
  else page:not-found($local-id)
};

(:
  ── FULL DUMP HANDLER: /semreg/dump.ttl ─────────────────
  Returns the complete vocabulary as Turtle.
:)
declare
  %rest:path('/semreg/dump.ttl')
  %rest:GET
  %output:media-type('text/turtle')
  %output:encoding('UTF-8')
function page:get-dump()
{
  let $ttl-path :=
    file:base-dir() ||
    '../vocabularies/databom-stewardship/concept_scheme.ttl'
  return (
    page:ok-response('text/turtle; charset=UTF-8'),
    if (file:exists($ttl-path))
    then file:read-text($ttl-path)
    else 'error: vocabulary file not found at ' || $ttl-path
  )
};

(:
  ── CONCEPT SCHEME 303 REDIRECT: /semreg/scheme ─────────
  Allows the ConceptScheme IRI to participate in content
  negotiation.  Clients dereferencing $page:scheme-iri are
  redirected to the full dump in the requested format.
:)
declare
  %rest:path('/semreg/scheme')
  %rest:GET
  %rest:header-param('Accept', '{$accept}', 'text/html')
function page:scheme-redirect($accept as xs:string)
{
  let $ext := page:determine-extension($accept)
  let $target :=
    if ($ext = 'htm') then '/semreg/'
    else '/semreg/dump.' || (if ($ext = 'json') then 'ttl' else $ext)
  return
  <rest:response>
    <http:response status="303">
      <http:header name="location" value="{$target}"/>
      <http:header name="Vary" value="Accept"/>
      <http:header name="Access-Control-Allow-Origin" value="*"/>
    </http:response>
  </rest:response>
};

(:
  ── FULL-TEXT SEARCH: /semreg/search?q=… ────────────────
  Matches q (case-insensitive) against prefLabel and altLabel.
  Returns an HTML results page.
:)
declare
  %rest:path('/semreg/search')
  %rest:GET
  %rest:query-param('q', '{$q}', '')
  %output:media-type('text/html')
  %output:encoding('UTF-8')
function page:search-html($q as xs:string)
{
  let $graph   := page:graph()
  let $q-lower := lower-case(normalize-space($q))
  let $hits :=
    if ($q-lower = '') then ()
    else
      $graph/rdf:RDF/rdf:Description[
        skos:prefLabel[@xml:lang='en']][
        some $lbl in (
          skos:prefLabel[@xml:lang='en'],
          skos:altLabel[@xml:lang='en'])
        satisfies contains(lower-case($lbl), $q-lower)]
  return (
  page:ok-response('text/html; charset=UTF-8'),
  <html xmlns="http://www.w3.org/1999/xhtml" lang="en">
    <head>
      <meta charset="UTF-8"/>
      <title>Search — {$page:vocab-label}</title>
      <style>
        body {{ font-family: Arial, sans-serif;
               max-width: 820px; margin: 2em auto;
               padding: 0 1em; color: #1a1a1a; }}
        h1 {{ color: #1A5C5C; }}
        form {{ margin: 1em 0; }}
        input[type=text] {{ width: 60%; padding: 0.4em;
          border: 1px solid #aaa; border-radius: 3px; }}
        input[type=submit] {{ padding: 0.4em 1em;
          background: #1A5C5C; color: #fff; border: none;
          border-radius: 3px; cursor: pointer; }}
        .result {{ margin: 0.8em 0; padding: 0.5em;
          border-left: 3px solid #1A5C5C; }}
        .result a {{ font-weight: bold; color: #1A5C5C;
          text-decoration: none; }}
        .result a:hover {{ text-decoration: underline; }}
        .defn {{ font-size: 0.9em; color: #444;
          margin-top: 0.2em; }}
        .iri {{ font-family: monospace; font-size: 0.78em;
          color: #888; }}
        .count {{ color: #555; font-size: 0.9em; }}
        a.back {{ color: #1A5C5C; }}
      </style>
    </head>
    <body>
      <h1>Search {$page:vocab-label}</h1>
      <form method="get" action="/semreg/search">
        <input type="text" name="q"
          value="{$q}" placeholder="Enter search term…"/>
        <input type="submit" value="Search"/>
      </form>
      {if ($q-lower != '')
       then
         <p class="count">
           {count($hits)} result{if (count($hits)=1) then '' else 's'}
           for "<strong>{$q}</strong>"
         </p>
       else ()}
      {if ($q-lower != '' and empty($hits))
       then <p>No concepts matched your query.</p>
       else ()}
      {for $c in $hits
       order by lower-case(
         string($c/skos:prefLabel[@xml:lang='en']))
       let $iri     := string($c/@rdf:about)
       let $local   := substring-after($iri, $page:base-iri)
       let $label   := string($c/skos:prefLabel[@xml:lang='en'])
       let $defn    := $c/skos:definition[@xml:lang='en']
       return
       <div class="result">
         <a href="{$local}.htm">{$label}</a>
         <div class="iri">{$iri}</div>
         {if ($defn)
          then <div class="defn">{string($defn[1])}</div>
          else ()}
       </div>}
      <p><a class="back" href="/semreg/">← Back to index</a></p>
    </body>
  </html>
  )
};

(:
  ── SEARCH AS JSON-LD: /semreg/search.json?q=… ──────────
  Machine-readable version of the search endpoint.
  Returns a JSON-LD array of matching concept stubs.
:)
declare
  %rest:path('/semreg/search.json')
  %rest:GET
  %rest:query-param('q', '{$q}', '')
  %output:media-type('application/ld+json')
  %output:encoding('UTF-8')
function page:search-jsonld($q as xs:string)
{
  let $graph   := page:graph()
  let $q-lower := lower-case(normalize-space($q))
  let $hits :=
    if ($q-lower = '') then ()
    else
      $graph/rdf:RDF/rdf:Description[
        skos:prefLabel[@xml:lang='en']][
        some $lbl in (
          skos:prefLabel[@xml:lang='en'],
          skos:altLabel[@xml:lang='en'])
        satisfies contains(lower-case($lbl), $q-lower)]
  let $items := string-join(
    (for $c in $hits
     order by lower-case(
       string($c/skos:prefLabel[@xml:lang='en']))
     let $iri   := string($c/@rdf:about)
     let $label := string($c/skos:prefLabel[@xml:lang='en'])
     return string-join((
       '    {',
       '      "@id": "' || page:escape-json($iri) || '",',
       '      "@type": "skos:Concept",',
       '      "prefLabel": {"@value": "' ||
         page:escape-json($label) || '", "@language": "en"}',
       '    }'
     ), '&#10;')),
    ',&#10;')
  return (
    page:ok-response('application/ld+json; charset=UTF-8'),
    string-join((
      '{',
      '  "@context": {',
      '    "skos": "http://www.w3.org/2004/02/skos/core#",',
      '    "prefLabel": {"@id": "skos:prefLabel"},',
      '    "inScheme":  {"@id": "skos:inScheme", "@type": "@id"}',
      '  },',
      '  "query": "' || page:escape-json($q) || '",',
      '  "results": [',
      $items,
      '  ]',
      '}'
    ), '&#10;')
  )
};

(:
  ── VOCABULARY INDEX: /semreg/ ───────────────────────────
  Human-readable alphabetical index of all concepts.
:)
declare
  %rest:path('/semreg/')
  %rest:GET
  %output:media-type('text/html')
  %output:encoding('UTF-8')
function page:get-index()
{
  let $graph    := page:graph()
  let $concepts := $graph/rdf:RDF/rdf:Description[
    skos:prefLabel[@xml:lang='en']]
  return (
  page:ok-response('text/html; charset=UTF-8'),
  <html xmlns="http://www.w3.org/1999/xhtml" lang="en">
    <head>
      <meta charset="UTF-8"/>
      <meta name="viewport"
        content="width=device-width, initial-scale=1"/>
      <title>{$page:vocab-label} — AgGateway semreg</title>
      <style>
        body {{ font-family: Arial, sans-serif;
               max-width: 820px; margin: 2em auto;
               padding: 0 1em; }}
        h1 {{ color: #1A5C5C; }}
        .search {{ margin: 1em 0; }}
        .search input[type=text] {{ width: 55%;
          padding: 0.4em; border: 1px solid #aaa;
          border-radius: 3px; }}
        .search input[type=submit] {{ padding: 0.4em 1em;
          background: #1A5C5C; color: #fff; border: none;
          border-radius: 3px; cursor: pointer; }}
        .concept {{ margin: 0.4em 0; }}
        a {{ color: #1A5C5C; }}
        .iri {{ font-family: monospace; font-size: 0.8em;
               color: #666; }}
        .actions {{ margin: 1.2em 0; }}
        .actions a {{ margin-right: 1em; }}
      </style>
    </head>
    <body>
      <h1>{$page:vocab-label}</h1>
      <p>AgGateway WG35 — DataBOM Stewardship Metadata</p>

      <form class="search" method="get"
        action="/semreg/search">
        <input type="text" name="q"
          placeholder="Search concepts…"/>
        <input type="submit" value="Search"/>
      </form>

      <div class="actions">
        <a href="dump.ttl">Download full vocabulary (Turtle)</a>
        <a href="scheme">ConceptScheme (RDF)</a>
      </div>

      <h2>All concepts ({count($concepts)})</h2>
      {for $c in $concepts
       order by lower-case(
         string($c/skos:prefLabel[@xml:lang='en']))
       let $iri     := string($c/@rdf:about)
       let $local   := substring-after($iri, $page:base-iri)
       let $label   := string($c/skos:prefLabel[@xml:lang='en'])
       return
       <div class="concept">
         <a href="{$local}.htm">{$label}</a>
         <span class="iri"> ({$iri})</span>
       </div>}
    </body>
  </html>
  )
};
