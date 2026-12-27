function [bucketName, prefix] = parseRepositoryIRI(repositoryIRI)
% parseRepositoryIRI - Data-proxy bucket and folder of a file repository IRI
%
% Syntax:
%   [bucketName, prefix] = omkg.internal.util.parseRepositoryIRI(repositoryIRI)
%
% Description:
%   Returns the EBRAINS data-proxy bucket that holds the files of a file
%   repository, and the folder of that bucket the repository is. Two forms
%   of IRI are read:
%
%     https://data-proxy.ebrains.eu/api/v1/buckets/<bucket>[/<folder>]
%         The bucket and folder are in the path. A "prefix" query
%         parameter, as the listing endpoint of the data-proxy takes it,
%         names the folder too. The deprecated form ".../v1/public/buckets/"
%         is read the same way.
%
%     https://object.cscs.ch/v1/AUTH_<project>/<container>[/<folder>]
%         A container of the CSCS object store. The data-proxy serves the
%         container <container> of project AUTH_<project> as the bucket
%         p<first five characters of project>-<container>.
%
% Input Arguments:
%   repositoryIRI - The IRI of an openMINDS FileRepository
%       Type: string scalar
%
% Output Arguments:
%   bucketName - Name of the data-proxy bucket
%       Type: string scalar
%   prefix - Folder of the bucket, ending in "/", or "" for the whole bucket
%       Type: string scalar
%
% Errors:
%   OMKG:downloadDatasetFiles:UnsupportedRepository - The IRI is of neither form.

    arguments
        repositoryIRI (1,1) string
    end

    uri = matlab.net.URI(repositoryIRI);
    % URI keeps percent-encoded characters of the path as they are written
    segments = arrayfun(@decodePercentEncoding, uri.Path(strlength(uri.Path) > 0));
    host = lower(string(uri.Host));

    if host == "data-proxy.ebrains.eu" && numel(segments) >= 4 ...
            && isequal(segments(1:2), ["api", "v1"]) ...
            && (segments(3) == "buckets" || (segments(3) == "public" && numel(segments) >= 5 && segments(4) == "buckets"))
        bucketIndex = 4 + (segments(3) == "public");
        bucketName = segments(bucketIndex);
        folder = join(segments(bucketIndex+1:end), "/");
        queryNames = string({uri.Query.Name});
        if any(queryNames ~= "prefix")
            throwUnsupported(repositoryIRI)
        elseif ~isempty(queryNames)
            folder = string(uri.Query(1).Value);
        end

    elseif host == "object.cscs.ch" && numel(segments) >= 3 && segments(1) == "v1" ...
            && startsWith(segments(2), "AUTH_") && isempty(uri.Query)
        project = extractAfter(segments(2), "AUTH_");
        if strlength(project) < 5
            throwUnsupported(repositoryIRI)
        end
        bucketName = "p" + extractBefore(project, 6) + "-" + segments(3);
        folder = join(segments(4:end), "/");

    else
        throwUnsupported(repositoryIRI)
    end

    if ismissing(folder)
        folder = "";
    end
    folder = regexprep(folder, "^/+|/+$", "");
    if folder == ""
        prefix = "";
    else
        prefix = folder + "/";
    end
end

function throwUnsupported(repositoryIRI)
    error("OMKG:downloadDatasetFiles:UnsupportedRepository", ...
        "omkg.downloadDatasetFiles reads files from data-proxy buckets and CSCS object store containers, " + ...
        "and cannot read the file repository ""%s"".", repositoryIRI)
end

function decoded = decodePercentEncoding(text)
% decodePercentEncoding - Replace %XX sequences with the UTF-8 characters they encode
    bytes = unicode2native(char(text), "UTF-8");
    decodedBytes = zeros(1, numel(bytes), "uint8");
    numDecoded = 0;
    i = 1;
    while i <= numel(bytes)
        if bytes(i) == '%' && i + 2 <= numel(bytes) && all(isstrprop(char(bytes(i+1:i+2)), "xdigit"))
            byte = uint8(hex2dec(char(bytes(i+1:i+2))));
            i = i + 3;
        else
            byte = bytes(i);
            i = i + 1;
        end
        numDecoded = numDecoded + 1;
        decodedBytes(numDecoded) = byte;
    end
    decoded = string(native2unicode(decodedBytes(1:numDecoded), "UTF-8"));
end
