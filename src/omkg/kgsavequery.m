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
%   instance; so is a record with the query type that is also of another
%   type or holds openMINDS properties. When storing query fails after the
%   delete, the old query is stored again, unless the failure leaves it
%   open whether query was stored (a timeout, 502 or 504) and a query is
%   found under Identifier.
%
%   query is checked to be the JSON text of an object before any request
%   is sent.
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
%   OMKG:kgsavequery:InvalidQuery - query is not the JSON text of an
%       object. Nothing is sent.
%
%   OMKG:kgsavequery:NotAQuery - Identifier names a KG instance that is
%       not a stored query, or a record that has the query type but also
%       another type or openMINDS properties. Nothing is changed.
%
%   OMKG:kgsavequery:SpaceMismatch - Space names a space other than the
%       one the query under Identifier is stored in. Nothing is changed.
%
%   OMKG:kgsavequery:ReplaceFailed - The query under Identifier was
%       deleted, but the KG refused to store query. The old query is
%       stored again; the message says whether that worked, and names the
%       file in tempdir that holds the old query when it did not. The
%       cause holds the KG's error.
%
%   OMKG:kgsavequery:ReplaceUncertain - The KG did not confirm that query
%       was stored (a timeout, 502 or 504), but a query is stored under
%       Identifier, most likely query. The old query is not stored again.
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

    mustBeJsonObject(query)
    if ~isfield(options, "Space")
        options.Space = "";
    end

    if options.Identifier == ""
        uuid = string(matlab.lang.internal.uuid());
        stored = struct("Space", "", "Payload", "");
    else
        uuid = omkg.internal.util.getIdentifierUUID(options.Identifier);
        omkg.internal.validator.mustBeValidUUID(uuid)
        stored = readStoredQuery(uuid, options);
    end

    if stored.Space == ""
        space = options.Space;
        if space == ""
            space = "myspace";
        end
        options.Client.saveQuery(uuid, query, "space", space, Server=options.Server);
    else
        replaceStoredQuery(uuid, query, stored, options)
    end
    identifier = omkg.internal.constants.KgInstanceIRIPrefix + "/" + uuid;
end

function mustBeJsonObject(query)
% mustBeJsonObject - Refuse a query that is not the JSON text of an object
%
%   Checked before any request, so that text such as a file name passed
%   without fileread never reaches the KG, and never replaces a stored
%   query.
    % jsondecode reads an array of one object as that object, so the
    % text must also start with "{".
    try
        decoded = jsondecode(char(query));
        isObject = isstruct(decoded) && isscalar(decoded) && startsWith(strtrim(query), "{");
    catch
        isObject = false;
    end
    if ~isObject
        error("OMKG:kgsavequery:InvalidQuery", ...
            "query must be the JSON text of a query specification, a JSON object. " + ...
            "To store a query from a file, pass fileread(filename).")
    end
end

function stored = readStoredQuery(uuid, options)
% readStoredQuery - The space and the payload of the query stored under uuid
%
%   Returns a struct with the fields Space and Payload, both "" when no
%   instance is stored under uuid. Payload is the stored query as the KG
%   returns it, with its keys unchanged, so that it can be stored again.
%
%   The KG answers NotFound for a UUID only when no query is stored there,
%   so an instance found under it by the instance API is something else,
%   and is refused. A record with the query type that is also of another
%   type, or holds openMINDS properties, is an instance that a query was
%   once merged into, and is refused too.
    META_SPACE = "https://core.kg.ebrains.eu/vocab/meta/space";
    QUERY_TYPE = "https://core.kg.ebrains.eu/vocab/meta/type/Query";

    try
        body = options.Client.getQuery(uuid, Server=options.Server, RawOutput=true);
    catch ME
        if ME.identifier ~= "EBRAINS:KG_API:getQuery:NotFound"
            rethrow(ME)
        end
        throwIfInstanceExists(uuid, options)
        stored = struct("Space", "", "Payload", "");
        return
    end

    record = jsondecode(char(body)).data;
    types = reshape(string(record.x_type), 1, []);
    otherKinds = types(types ~= QUERY_TYPE);
    if any(startsWith(fieldnames(record), "https___openminds_"))
        otherKinds(end+1) = "openMINDS properties";
    end
    if ~isempty(otherKinds)
        error("OMKG:kgsavequery:NotAQuery", ...
            "The KG instance %s has the query type but also %s. It is left " + ...
            "unchanged. Give the UUID of a stored query, or leave out Identifier " + ...
            "to store a new query.", uuid, strjoin(otherKinds, ", "))
    end

    stored = struct("Space", string(record.(matlab.lang.makeValidName(META_SPACE))), ...
        "Payload", extractDataObject(body));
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

function replaceStoredQuery(uuid, query, stored, options)
% replaceStoredQuery - Delete the query stored under uuid and store query there
%
%   When storing query fails after the delete, the old query is stored
%   again under uuid, and the error says whether that worked; when that
%   fails too, the old query is written to a file in tempdir. A timeout,
%   502 or 504 does not tell whether the KG stored query, so the UUID is
%   read back first: a query found there is left as it is.
    if options.Space ~= "" && options.Space ~= stored.Space
        error("OMKG:kgsavequery:SpaceMismatch", ...
            "The query %s is stored in the space ""%s"", not ""%s"". Leave out " + ...
            "Space to replace it in its space.", uuid, stored.Space, options.Space)
    end

    options.InstanceClient.deleteInstance(uuid, Server=options.Server);
    try
        options.Client.saveQuery(uuid, query, "space", stored.Space, Server=options.Server);
    catch cause
        if isUncertainOutcome(cause) && isQueryStored(uuid, options)
            ME = MException("OMKG:kgsavequery:ReplaceUncertain", ...
                "The KG did not confirm that the new query was stored under %s, but " + ...
                "a query is stored there, most likely the new one: the old one was " + ...
                "deleted. Check it with kgquery or store it again with kgsavequery.", uuid);
            throw(ME.addCause(cause))
        end

        try
            options.Client.saveQuery(uuid, stored.Payload, "space", stored.Space, ...
                Server=options.Server);
            restoreText = "The old query was stored again under the same UUID.";
        catch restoreCause
            restoreText = sprintf("Storing the old query again failed too (%s). " + ...
                "The old query is saved in the file %s.", restoreCause.message, ...
                writeQueryFile(uuid, stored.Payload));
        end
        ME = MException("OMKG:kgsavequery:ReplaceFailed", ...
            "Storing the new query under %s failed after the old query was deleted. %s", ...
            uuid, restoreText);
        throw(ME.addCause(cause))
    end
end

function tf = isUncertainOutcome(exception)
% isUncertainOutcome - Whether a failed request may have been carried out
%
%   EBRAINS-MATLAB raises a timeout with the MATLAB identifier and a 502
%   or 504 response as <prefix>:<operation>:BadGateway or GatewayTimeout.
    tf = exception.identifier == "MATLAB:webservices:Timeout" ...
        || endsWith(exception.identifier, [":BadGateway", ":GatewayTimeout"]);
end

function tf = isQueryStored(uuid, options)
% isQueryStored - Whether the KG holds a query under uuid; false when it cannot tell
    try
        options.Client.getQuery(uuid, Server=options.Server, RawOutput=true);
        tf = true;
    catch
        tf = false;
    end
end

function filePath = writeQueryFile(uuid, payload)
% writeQueryFile - Write a query to a new file in tempdir and return its path
    fileName = sprintf("kgsavequery-%s-%s.json", uuid, ...
        string(datetime("now", Format="yyyyMMdd'T'HHmmss")));
    filePath = string(fullfile(tempdir, fileName));
    writelines(payload, filePath)
end

function text = extractDataObject(body)
% extractDataObject - The text of the top-level "data" object of a KG response
%
%   jsondecode turns keys such as "@id" and full IRIs into field names, so
%   the object is cut from the response text to keep its keys unchanged.
    chars = char(body);
    depth = 0;
    isInString = false;
    isEscaped = false;
    tokenStart = 0;
    valueStart = 0;
    for i = 1:numel(chars)
        c = chars(i);
        if isInString
            if isEscaped
                isEscaped = false;
            elseif c == '\'
                isEscaped = true;
            elseif c == '"'
                isInString = false;
                isDataKey = depth == 1 && valueStart == 0 ...
                    && strcmp(chars(tokenStart+1:i-1), 'data');
                if isDataKey
                    offset = regexp(chars(i+1:end), '^\s*:\s*\{', 'end', 'once');
                    if ~isempty(offset)
                        valueStart = i + offset;
                    end
                end
            end
        elseif c == '"'
            isInString = true;
            tokenStart = i;
        elseif c == '{' || c == '['
            depth = depth + 1;
        elseif c == '}' || c == ']'
            depth = depth - 1;
            if valueStart > 0 && depth == 1
                text = string(chars(valueStart:i));
                return
            end
        end
    end
    error("OMKG:kgsavequery:UnreadableQuery", ...
        "The KG response for the stored query holds no ""data"" object.")
end
