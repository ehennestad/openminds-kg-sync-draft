classdef ConnectionOptions
% ConnectionOptions - The KG server and API client options shared by kgpull, kgsave and omkg.KGMetadataStore
%
%   The public properties of this class and its subclasses are the
%   name-value arguments of those functions, which declare them with
%   options.?<class>. Each option is therefore named, sized and validated
%   in one place. An option left empty takes its default from
%   omkg.internal.resolveOptions when the call starts:
%
%     Server - KG server. Default: the "DefaultServer" preference.
%     Client - KG instances API client. Default: a new
%              ebrains.kg.api.InstancesClient. Tests pass a mock here.
%
%   See also omkg.internal.PullOptions, omkg.internal.SaveOptions,
%   omkg.internal.StoreOptions, omkg.internal.resolveOptions

    properties
        Server ebrains.kg.enum.KGServer {mustBeScalarOrEmpty} = ebrains.kg.enum.KGServer.empty
        Client ebrains.kg.api.InstancesClient {mustBeScalarOrEmpty} = ebrains.kg.api.InstancesClient.empty
    end
end
