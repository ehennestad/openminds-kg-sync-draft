function [instances, incomingLinks] = kgpull(identifiers, options)
% KGPULL Download openMINDS instances from the EBRAINS Knowledge Graph
%
% Syntax:
%   instance = kgpull(identifier)
%   instances = kgpull(identifiers)
%   instances = kgpull(___, Name, Value)
%   [instances, incomingLinks] = kgpull(___)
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
%   omkg.KGMetadataStore takes the same options, to load a collection.
%
%   NumLinksToResolve - How many levels of links to follow and download
%       Type: double (nonnegative integer)
%       Default: 0, i.e. links are left as references. Each level costs one
%       request.
%
%   Stage - Stages to look in, in order of preference
%       Type: ebrains.kg.enum.KGStage vector
%       Default: ["IN_PROGRESS", "RELEASED"], i.e. the draft of an
%       instance, which holds every edit made since it was released, or
%       its released version when the KG has no draft of it. The same
%       preference applies to every linked instance that is downloaded.
%       Reading drafts needs read rights on their space. For a single
%       identifier, the KG answers a draft the user may not read with a
%       permission error (HTTP 403), which kgpull raises; the next stage
%       is tried only when the instance is not found (HTTP 404). When
%       several instances are downloaded in one request, including linked
%       instances, each one the KG does not return is looked up in the
%       next stage. Pass "RELEASED" to read released versions only.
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
%   incomingLinks - The links to the requested instances from other KG
%       instances, which the instances themselves do not hold
%       Type: table with one row per link and the columns Target (KG IRI
%       of the requested instance), Property (the openMINDS property of
%       the linking instance, such as "studiedSpecimen"), SourceType
%       (openMINDS type name of the linking instance), Source (its KG IRI)
%       and Space (its KG space). Asked for only when this output is
%       requested. The KG lists up to 1000 links per property and linking
%       type; a warning names any group with more.
%
% Errors:
%   OMKG:kgpull:NothingRead - none of the requested instances could be read.
%   A single identifier that the KG does not have raises the KG client's
%   NotFound error.
%
% Examples:
%   % Find the dataset versions that study a subject
%   [subject, links] = kgpull("12345678-1234-5678-9012-123456789012");
%   links(links.Property == "studiedSpecimen", :)
%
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
        options.?omkg.internal.PullOptions
    end

    omkg.internal.checkEnvironment()

    options = omkg.internal.resolveOptions("omkg.internal.PullOptions", options);
    incomingLinksPageSize = 0;
    if nargout > 1
        incomingLinksPageSize = IncomingLinksPageSize;
    end
    [~, instances, incomingLinks] = omkg.internal.kg.pullGraph( ...
        identifiers, options, incomingLinksPageSize);

    classNames = cellfun(@class, instances, 'UniformOutput', false);
    if isscalar(unique(classNames))
        instances = [instances{:}];
    end
end

function pageSize = IncomingLinksPageSize()
% IncomingLinksPageSize - Incoming links asked for per property and linking type
%
%   The KG lists 10 by default. A group with more than this many is
%   reported in a warning by omkg.internal.kg.readIncomingLinks.
    pageSize = 1000;
end
