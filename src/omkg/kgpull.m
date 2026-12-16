function instances = kgpull(identifiers, options)
% KGPULL Download openMINDS instances from the EBRAINS Knowledge Graph
%
% Syntax:
%   instance = kgpull(identifier)
%   instances = kgpull(identifiers)
%   instances = kgpull(___, Name, Value)
%
% Description:
%   Downloads the instances with the given Knowledge Graph identifiers and
%   returns them as openMINDS instances. Linked instances are returned as
%   references (instances that hold only an id) unless NumLinksToResolve is
%   raised. Links to controlled instances, such as a species or a unit, are
%   always returned as the matching instance of the openMINDS library.
%
%   Values the KG holds in a form openMINDS does not accept are changed
%   where the meaning is clear (a number written as text, a timestamp in a
%   date) and dropped otherwise. A KG node that cannot be read at all is
%   left out. Both are reported once per call, in a warning that names each
%   node and property.
%
% Input Arguments:
%   identifiers - KG identifiers of the instances to download
%       Type: string array
%       Each is a bare UUID or a full KG instance IRI. Several identifiers
%       are downloaded in one request.
%
% Name-Value Arguments:
%   NumLinksToResolve - How many levels of links to follow and download
%       Type: double (nonnegative integer)
%       Default: 0, i.e. links are left as references. Each level costs one
%       request.
%
%   Stage - Stages to look in, in order of preference
%       Type: ebrains.kg.enum.KGStage vector
%       Default: ["RELEASED", "IN_PROGRESS"], i.e. the published version
%       of an instance, or its draft if it is not released yet. The same
%       preference applies to every linked instance that is downloaded.
%       To edit an instance that is released, pass "IN_PROGRESS" to get
%       its draft rather than the published copy.
%
%   Server - KG server to download from
%       Type: ebrains.kg.enum.KGServer
%       Default: the "DefaultServer" preference.
%
%   Client - KG API client
%       Type: ebrains.kg.api.InstancesClient
%       Default: a new InstancesClient. Tests pass a mock client here.
%
% Output Arguments:
%   instances - The downloaded instances, in the order of identifiers
%       Type: openminds.Node array, or a cell array when the instances are
%       of different types. An instance that could not be read is left out.
%
% Errors:
%   OMKG:kgpull:NothingRead - none of the requested instances could be read.
%   A single identifier that the KG does not have raises the KG client's
%   NotFound error.
%
% Examples:
%   % Download one instance, leaving its links as references
%   person = kgpull("12345678-1234-5678-9012-123456789012");
%
%   % Follow links two levels deep
%   dataset = kgpull(datasetId, NumLinksToResolve=2);
%
%   % Download several instances in one request
%   people = kgpull([personId1, personId2, personId3]);
%
% See also: kgsave, kglist, kgdelete

    arguments
        identifiers (1,:) string {mustBeNonempty, omkg.internal.validator.mustBeValidKGIdentifier}
        options.NumLinksToResolve (1,1) double {mustBeNonnegative, mustBeInteger} = 0
        options.Stage (1,:) ebrains.kg.enum.KGStage {mustBeNonempty} = ["RELEASED", "IN_PROGRESS"]
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    nvPairs = namedargs2cell(options);
    [kgNodes, numRequestedNodes] = omkg.internal.kg.downloadGraph(identifiers, nvPairs{:});
    graph = omkg.internal.KGDeserializer().deserialize(kgNodes);

    % The requested instances, in the order the KG returned them, which is
    % the order they were asked for. An instance that could not be read is
    % not in the graph.
    graphIds = string(cellfun(@(instance) char(instance.id), graph, 'UniformOutput', false));
    requestedIds = string(cellfun(@(node) char(node.at_id), kgNodes(1:numRequestedNodes), ...
        'UniformOutput', false));
    [isRead, position] = ismember(requestedIds, graphIds);

    if ~any(isRead)
        error('OMKG:kgpull:NothingRead', ...
            ['None of the requested instances could be read. The warning ', ...
            'above says why for each one.'])
    end

    instances = graph(position(isRead));
    classNames = cellfun(@class, instances, 'UniformOutput', false);
    if isscalar(unique(classNames))
        instances = [instances{:}];
    end
end
