classdef PullOptions < omkg.internal.ConnectionOptions
% PullOptions - The name-value arguments of kgpull
%
%   NumLinksToResolve - How many levels of links to download. Default: 0
%   Stage             - Stages to look in, in order of preference.
%                       Default: ["IN_PROGRESS", "RELEASED"]
%
%   Server and Client are described in omkg.internal.ConnectionOptions.
%
%   See also kgpull, omkg.internal.resolveOptions

    properties
        NumLinksToResolve (1,1) double {mustBeNonnegative, mustBeInteger} = 0
        Stage (1,:) ebrains.kg.enum.KGStage {mustBeNonempty} = ["IN_PROGRESS", "RELEASED"]
    end
end
