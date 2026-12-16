classdef StoreOptions < omkg.internal.PullOptions & omkg.internal.SaveOptions
% StoreOptions - The name-value arguments of omkg.KGMetadataStore
%
%   Identifiers - KG identifiers (UUIDs or KG IRIs) of the instances that
%                 load downloads. Default: none.
%
%   The other options are those of kgpull (omkg.internal.PullOptions) and
%   kgsave (omkg.internal.SaveOptions), with the same names, defaults and
%   validation.
%
%   See also omkg.KGMetadataStore

    properties
        Identifiers (1,:) string {omkg.internal.validator.mustBeValidKGIdentifier} = string.empty(1, 0)
    end
end
