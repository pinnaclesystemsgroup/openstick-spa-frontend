(:
  load-semreg-db.xq
  Run once in BaseX GUI (or via basex CLI) to populate the
  semreg database from a Turtle vocabulary file.

  Usage — GUI:
    Open this file in BaseX GUI and press Run (F5).
    Optionally set $ttl-path below before running.

  Usage — CLI (overriding the path without editing this file):
    basex -b ttl-path=/path/to/concept_scheme.ttl load-semreg-db.xq

  Prerequisites:
    BaseX ≥ 10.x with the optional RDF module installed.
    Install: https://docs.basex.org/wiki/RDF_Module
    (Maven: org.basex:basex-rdf — or place basex-rdf-*.jar in
     BaseX's lib/ directory before starting the server.)

  After loading, start BaseX HTTP server to activate RESTXQ:
    basex -h   (GUI: Server → Start HTTP Server)
:)

(:
  ── CONFIGURATION ──────────────────────────────────────────
  $ttl-path   : absolute path to concept_scheme.ttl
  $db-name    : must match $page:db-name in restxq-semreg.xqm

  Override $ttl-path on the CLI with -b ttl-path=…
  (the CLI binding takes precedence over the default below).
:)
declare variable $ttl-path external :=
  file:resolve-path(
    '../vocabularies/databom-stewardship/concept_scheme.ttl',
    file:base-dir()
  );

declare variable $db-name := 'semreg-databom';

(:
  ── GUARD: RDF MODULE ──────────────────────────────────────
  rdf:parse() is provided by the optional BaseX RDF module.
  Fail early with a useful message if it is absent rather than
  letting BaseX throw a cryptic FOER0000.
:)
if (not(exists(function-lookup(
      xs:QName('rdf:parse'), 2))))
then error(xs:QName('err:XPST0017'),
  'BaseX RDF module not found. ' ||
  'Install basex-rdf-*.jar into BaseX lib/ and restart. ' ||
  'See: https://docs.basex.org/wiki/RDF_Module')
else (),

(:
  ── GUARD: SOURCE FILE ─────────────────────────────────────
:)
if (not(file:exists($ttl-path)))
then error(xs:QName('err:FOER0000'),
  'Turtle file not found: ' || $ttl-path || '&#10;' ||
  'Set $ttl-path in this script or pass -b ttl-path=… on the CLI.')
else (),

(:
  ── DROP EXISTING DATABASE ─────────────────────────────────
:)
let $existed := db:exists($db-name)
return (
  if ($existed) then db:drop($db-name) else (),

  (:
    ── PARSE AND LOAD ───────────────────────────────────────
    rdf:parse() converts Turtle → RDF/XML (an XML document).
    db:create() stores it as a single XML document named
    'vocabulary.rdf' inside the database.
  :)
  let $turtle  := file:read-text($ttl-path, 'UTF-8')
  let $rdf-xml := rdf:parse($turtle, 'text/turtle')

  (:
    ── VERIFY PARSE RESULT ──────────────────────────────────
    rdf:parse() returns an empty document on total failure
    rather than throwing; catch that case here.
  :)
  let $concept-count :=
    count($rdf-xml/rdf:RDF/rdf:Description[
      *[namespace-uri(.) =
        'http://www.w3.org/2004/02/skos/core#']])

  return
    if ($concept-count = 0)
    then error(xs:QName('err:FOER0000'),
      'rdf:parse() produced no SKOS descriptions. ' ||
      'Check that the Turtle file is valid and non-empty.')
    else (
      (:
        ── CREATE DATABASE ────────────────────────────────
        db:create($name, $content, $docname, $options)
        Options:
          chop  : strip ignorable whitespace (saves space)
          ftindex: full-text index (used by search endpoint)
      :)
      db:create(
        $db-name,
        $rdf-xml,
        'vocabulary.rdf',
        map {
          'chop':    true(),
          'ftindex': true()
        }
      ),

      (:
        ── CREATE ATTRIBUTE VALUE INDEX ───────────────────
        Used by every lookup on @rdf:about (concept-exists,
        all serializers) and @rdf:resource (broader/narrower).
        Without this index each request does a full scan.
      :)
      db:create-index($db-name, 'attribute'),

      (:
        ── CREATE TEXT INDEX ──────────────────────────────
        Used by the search endpoint's contains() calls over
        prefLabel and altLabel text nodes.
      :)
      db:create-index($db-name, 'text'),

      (:
        ── OPTIMIZE ───────────────────────────────────────
        Flush and rebuild internal structures so the first
        RESTXQ request hits warm, compact storage.
      :)
      db:optimize($db-name, true()),

      (:
        ── REPORT ─────────────────────────────────────────
      :)
      string-join((
        if ($existed)
          then '✓ Dropped existing database "' || $db-name || '"'
          else '  (no existing database to drop)',
        '✓ Loaded ' || $concept-count ||
          ' SKOS description(s) from:',
        '  ' || $ttl-path,
        '✓ Indexes created: attribute, text, full-text',
        '✓ Database optimized',
        '',
        'Database "' || $db-name || '" is ready.',
        'Start the BaseX HTTP server to activate RESTXQ.'
      ), '&#10;')
    )
)
