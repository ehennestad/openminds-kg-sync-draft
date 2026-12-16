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
%   UUID, in the space Space. With Identifier, the query stored under it
%   is replaced by query and stays in the space it is stored in; a Space
%   given with Identifier must name that space, or the KG refuses it.
%
% Input Arguments:
%   query - The JSON text of a query specification, as kgquery takes it
%       Type: string
%
% Name-Value Arguments:
%   Identifier - UUID or KG IRI of a stored query to replace.
%       Default: "", store a new query.
%
%   Space - KG space to store a new query in. Default: "myspace", the
%       user's private space. With Identifier: not sent unless given.
%
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG query API client. Default: a new QueriesClient. Tests pass
%       a mock client here.
%
% Output Arguments:
%   identifier - KG IRI of the stored query
%       Type: string
%
% Errors:
%   EBRAINS:KG_API:saveQuery:<status> - The KG refused to store the query,
%       for example Conflict when Identifier names a query stored in a
%       space other than Space.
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
    end

    spaceArgs = {};
    if options.Identifier == ""
        uuid = string(matlab.lang.internal.uuid());
        if ~isfield(options, "Space")
            options.Space = "myspace";
        end
    else
        uuid = omkg.internal.util.getIdentifierUUID(options.Identifier);
        omkg.internal.validator.mustBeValidUUID(uuid)
    end
    if isfield(options, "Space")
        spaceArgs = {"space", options.Space};
    end

    options.Client.saveQuery(uuid, query, spaceArgs{:}, Server=options.Server);
    identifier = omkg.internal.constants.KgInstanceIRIPrefix + "/" + uuid;
end
