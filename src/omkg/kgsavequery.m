function identifier = kgsavequery(query, options)
% KGSAVEQUERY Store a query in the EBRAINS Knowledge Graph
%
% Syntax:
%   identifier = kgsavequery(query)
%   identifier = kgsavequery(query, Name=Value)
%
% Description:
%   Stores the query specification query in the KG and returns the KG IRI
%   it is stored under. kgquery runs a stored query by that identifier.
%
%   Without Identifier, the query is stored as a new query under a new
%   UUID, in the space Space.
%
%   With Identifier, the query stored under that UUID is replaced: it is
%   deleted, and query is stored under the same UUID in the same space.
%   The KG merges a query sent to an existing record into that record, so
%   a key of the old query that query leaves out, such as a top-level
%   "filter", would otherwise stay in effect. When nothing is stored under
%   Identifier, query is stored there as a new query, in Space. An
%   Identifier that names an instance other than a stored query, such as a
%   dataset, is refused, because the KG would add the query to that
%   instance.
%
% Input Arguments:
%   query - The JSON text of a query specification, as kgquery takes it
%       Type: string
%
% Name-Value Arguments:
%   Identifier - UUID or KG IRI of a stored query to replace, or the UUID
%       to store a new query under.
%       Default: "", store a new query under a new UUID.
%
%   Space - KG space to store a new query in. Default: "myspace", the
%       user's private space. When Identifier names a stored query, Space
%       must name the space it is stored in, or be left out.
%
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG query API client. Default: a new QueriesClient. Tests pass
%       a mock client here.
%
%   InstanceClient - KG instance API client, used with Identifier to look
%       up the instance and to delete the stored query. Default: a new
%       InstancesClient. Tests pass a mock client here.
%
% Output Arguments:
%   identifier - KG IRI of the stored query
%       Type: string
%
% Errors:
%   OMKG:kgsavequery:NotAQuery - Identifier names a KG instance that is
%       not a stored query. Nothing is changed.
%
%   OMKG:kgsavequery:SpaceMismatch - Space names a space other than the
%       one the query under Identifier is stored in. Nothing is changed.
%
%   OMKG:kgsavequery:ReplaceFailed - The query under Identifier was
%       deleted, but the KG refused to store query. The message names the
%       call that stores it; the cause holds the KG's error.
%
%   EBRAINS:KG_API:<operation>:<status> - The KG refused a request, for
%       example saveQuery:BadRequest for an invalid query specification
%       or deleteInstance:Forbidden for a query the user may not delete.
%
% Example:
%   queryId = kgsavequery(fileread("datasetsByName.json"));
%   datasets = kgquery(queryId);
%
% See also: kgquery

    arguments
        query (1,1) string {mustBeNonzeroLengthText}
        options.Identifier (1,1) string = ""
        options.Space (1,1) string {mustBeNonzeroLengthText}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.QueriesClient = ebrains.kg.api.QueriesClient()
        options.InstanceClient (1,1) ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    if ~isfield(options, "Space")
        options.Space = "";
    end

    if options.Identifier == ""
        uuid = string(matlab.lang.internal.uuid());
        storedSpace = "";
    else
        uuid = omkg.internal.util.getIdentifierUUID(options.Identifier);
        omkg.internal.validator.mustBeValidUUID(uuid)
        storedSpace = readStoredQuerySpace(uuid, options);
    end

    if storedSpace == ""
        space = options.Space;
        if space == ""
            space = "myspace";
        end
        options.Client.saveQuery(uuid, query, "space", space, Server=options.Server);
    else
        replaceStoredQuery(uuid, query, storedSpace, options)
    end
    identifier = omkg.internal.constants.KgInstanceIRIPrefix + "/" + uuid;
end

function space = readStoredQuerySpace(uuid, options)
% readStoredQuerySpace - The space of the query stored under uuid, or ""
%
%   Returns "" when no instance is stored under uuid. The KG answers
%   NotFound for a stored query's UUID only when no query is stored there,
%   so an instance found under it by the instance API is something else,
%   and is refused.
    META_SPACE = "https://core.kg.ebrains.eu/vocab/meta/space";

    try
        body = options.Client.getQuery(uuid, Server=options.Server, RawOutput=true);
    catch ME
        if ME.identifier ~= "EBRAINS:KG_API:getQuery:NotFound"
            rethrow(ME)
        end
        throwIfInstanceExists(uuid, options)
        space = "";
        return
    end

    response = jsondecode(char(body));
    space = string(response.data.(matlab.lang.makeValidName(META_SPACE)));
end

function throwIfInstanceExists(uuid, options)
% throwIfInstanceExists - Refuse a UUID that names an instance, not a query
    try
        options.InstanceClient.getInstance(uuid, "IN_PROGRESS", Server=options.Server);
    catch ME
        if ME.identifier == "EBRAINS:KG_API:getInstance:NotFound"
            return
        end
        rethrow(ME)
    end
    error("OMKG:kgsavequery:NotAQuery", ...
        "The KG instance %s is not a stored query. Give the UUID of a stored " + ...
        "query, or leave out Identifier to store a new query.", uuid)
end

function replaceStoredQuery(uuid, query, storedSpace, options)
% replaceStoredQuery - Delete the query stored under uuid and store query there
    if options.Space ~= "" && options.Space ~= storedSpace
        error("OMKG:kgsavequery:SpaceMismatch", ...
            "The query %s is stored in the space ""%s"", not ""%s"". Leave out " + ...
            "Space to replace it in its space.", uuid, storedSpace, options.Space)
    end

    options.InstanceClient.deleteInstance(uuid, Server=options.Server);
    try
        options.Client.saveQuery(uuid, query, "space", storedSpace, Server=options.Server);
    catch cause
        ME = MException("OMKG:kgsavequery:ReplaceFailed", ...
            "The query %s was deleted, but storing the new query failed. Store " + ...
            "it with kgsavequery(query, Identifier=""%s"", Space=""%s"").", ...
            uuid, uuid, storedSpace);
        throw(ME.addCause(cause))
    end
end
